{ pkgs }:

# Rift - tiling window manager for macOS (https://github.com/acsandmann/rift)
#
# Not in nixpkgs, so this repackages the upstream universal release binary.
#
# Pieces:
#   - rift / rift-cli binaries, copied byte-for-byte from the release
#     (dontFixup: stripping or re-signing would change the cdhash). macOS
#     ties the Accessibility grant to the binary's path and cdhash, so the
#     binary derivation must depend on nothing but the release tarball -
#     then a re-grant is only needed when bumping `version`.
#   - a LaunchAgent (label matches upstream's `rift service install`) that
#     runs the store-path binary at login, installed by `rift-apply`
#   - config template in share/rift/config.toml
#
# Config is intentionally NOT managed declaratively: rift hot-reloads
# ~/.config/rift/config.toml and its Settings window (`rift-cli settings`)
# writes to it, so it must stay a real writable file. `rift-apply` only seeds
# it from the template when missing. To commit changes:
#   cp ~/.config/rift/config.toml packages/rift/config/
#   git add packages/rift/config/ && git commit -m "feat(rift): update config"

let
  inherit (pkgs) lib;
  dotfilesLib = import ../../lib { inherit pkgs; };

  label = "git.acsandmann.rift";

  rift-unwrapped = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "rift";
    version = "0.8.7";

    src = pkgs.fetchurl {
      url = "https://github.com/acsandmann/rift/releases/download/v${version}/rift-universal-macos-${version}.tar.gz";
      sha256 = "07cg0x33z6hwc9xrcl3i97vgc9nbj5vmakbd0mcgp4c5mmslwrjs";
    };

    # Tarball has files at the top level, no wrapping directory.
    sourceRoot = ".";

    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 rift $out/bin/rift
      install -Dm755 rift-cli $out/bin/rift-cli
      install -Dm644 rift.default.toml $out/share/rift/rift.default.toml
      runHook postInstall
    '';

    meta = dotfilesLib.mkMeta {
      description = "Tiling window manager for macOS";
      homepage = "https://github.com/acsandmann/rift";
      license = lib.licenses.asl20;
      mainProgram = "rift";
    } // {
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # Kept out of rift-unwrapped on purpose: TCC keys the Accessibility grant
  # on the binary's path too, so anything that changes rift-unwrapped's store
  # path (like a config edit) would force a re-grant.
  riftConfig = dotfilesLib.buildConfig {
    name = "rift";
    src = ./config;
  };

  # Mirrors the plist `rift service install` generates, except: binary is the
  # store path (upgrades atomically with the profile), PATH is minimal instead
  # of a snapshot of the installing shell's PATH (~/.nix-profile/bin is there
  # so `run_on_start` can call rift-cli), and logs go to ~/Library/Logs.
  launchAgentApply = dotfilesLib.mkLaunchAgentApply {
    name = "rift-launchagent-apply";
    inherit label;
    plist = ''
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
        <key>Label</key>
        <string>${label}</string>
        <key>ProgramArguments</key>
        <array>
          <string>${rift-unwrapped}/bin/rift</string>
        </array>
        <key>EnvironmentVariables</key>
        <dict>
          <key>PATH</key>
          <string>@HOME@/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
          <key>RUST_LOG</key>
          <string>error,warn,info</string>
        </dict>
        <key>RunAtLoad</key>
        <true/>
        <key>KeepAlive</key>
        <dict>
          <key>SuccessfulExit</key>
          <false/>
          <key>Crashed</key>
          <true/>
        </dict>
        <key>StandardOutPath</key>
        <string>@HOME@/Library/Logs/rift.out.log</string>
        <key>StandardErrorPath</key>
        <string>@HOME@/Library/Logs/rift.err.log</string>
        <key>ProcessType</key>
        <string>Interactive</string>
        <key>LimitLoadToSessionType</key>
        <string>Aqua</string>
        <key>Nice</key>
        <integer>-20</integer>
      </dict>
      </plist>
    '';
  };

  riftApply = pkgs.writeShellScriptBin "rift-apply" ''
    set -euo pipefail

    config_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/rift"
    if [ ! -e "$config_dir/config.toml" ]; then
      echo "[INFO] Seeding $config_dir/config.toml from template"
      mkdir -p "$config_dir"
      cp ${riftConfig}/share/rift/config.toml "$config_dir/config.toml"
      chmod 600 "$config_dir/config.toml"
    fi

    ${launchAgentApply}/bin/rift-launchagent-apply
  '';

  # Upstream's `rift service <cmd>` / `rift-cli service <cmd>` regenerate the
  # LaunchAgent plist from scratch, pointing at whichever binary ran them
  # (e.g. ~/.nix-profile/bin/rift). That clobbers the managed plist and, with
  # a different binary path, makes macOS ask for Accessibility again. These
  # wrappers route `service` to the managed plist and pass everything else
  # straight through. The LaunchAgent runs the unwrapped binary, so the
  # wrappers never touch the Accessibility grant.
  serviceShim = ''
    if [ "''${1:-}" = "service" ]; then
      shift
      domain="gui/$(id -u)"
      target="$domain/${label}"
      plist="$HOME/Library/LaunchAgents/${label}.plist"
      loaded() { launchctl print "$target" >/dev/null 2>&1; }
      case "''${1:-}" in
        install)
          exec ${riftApply}/bin/rift-apply ;;
        uninstall)
          launchctl bootout "$target" 2>/dev/null || true
          rm -f "$plist"
          echo "[INFO] Uninstalled ${label} (rift-apply / dotfiles-apply reinstalls it)" ;;
        start)
          if loaded; then exec launchctl kickstart "$target"; else exec ${riftApply}/bin/rift-apply; fi ;;
        stop)
          exec launchctl bootout "$target" ;;
        restart)
          if loaded; then exec launchctl kickstart -k "$target"; else exec ${riftApply}/bin/rift-apply; fi ;;
        *)
          echo "Usage: $(basename "$0") service <install|uninstall|start|stop|restart>" >&2
          echo "(dotfiles-managed: operates on the Nix-generated ${label} LaunchAgent)" >&2
          [ -z "''${1:-}" ] && exit 2
          case "$1" in -h|--help|help) exit 0 ;; *) exit 2 ;; esac ;;
      esac
      exit 0
    fi
  '';

  mkWrapper = bin: pkgs.writeShellScriptBin bin ''
    set -euo pipefail
    ${serviceShim}
    exec ${rift-unwrapped}/bin/${bin} "$@"
  '';

  riftBins = pkgs.runCommand "rift-bins-${rift-unwrapped.version}" { } ''
    mkdir -p $out/bin $out/share/rift
    ln -s ${mkWrapper "rift"}/bin/rift $out/bin/rift
    ln -s ${mkWrapper "rift-cli"}/bin/rift-cli $out/bin/rift-cli
    ln -s ${rift-unwrapped}/share/rift/rift.default.toml $out/share/rift/rift.default.toml
  '';

in
pkgs.symlinkJoin {
  name = "rift-configured-${rift-unwrapped.version}";
  paths = [ riftBins riftConfig riftApply ];

  passthru = {
    unwrapped = rift-unwrapped;
    inherit (rift-unwrapped) version;
    # Consumed by lib.mkDotfilesApply. Idempotent: leaves a running rift
    # alone unless the plist (i.e. the binary's store path) changed.
    activationCommand = "rift-apply";
  };

  meta = rift-unwrapped.meta // {
    description = "Rift tiling window manager with LaunchAgent and config template";
  };
}
