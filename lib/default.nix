{ pkgs }:

# Shared utilities for dotfiles packages
# Provides consistent patterns for wrapping, config building, and metadata

let
  inherit (pkgs) lib;
in
rec {
  # Standard wrapper for CLI tools with configuration files
  # Wraps a package and sets an environment variable pointing to config
  #
  # Example:
  #   wrapWithConfig {
  #     package = pkgs.starship;
  #     configPath = ./starship.toml;
  #     envVar = "STARSHIP_CONFIG";
  #   }
  wrapWithConfig = { package, configPath, envVar ? "CONFIG_FILE" }:
    pkgs.symlinkJoin {
      name = "${package.pname or package.name}-configured";
      paths = [ package ];
      buildInputs = [ pkgs.makeWrapper ];

      postBuild = ''
        for bin in $out/bin/*; do
          wrapProgram "$bin" --set ${envVar} ${configPath}
        done
      '';

      passthru = {
        unwrapped = package;
        version = package.version or "unknown";
      };

      meta = package.meta or {};
    };

  # Standard config directory builder
  # Creates a derivation that installs config files to /share/{name}
  #
  # Example:
  #   buildConfig {
  #     name = "foo";
  #     src = ./config;
  #   }
  buildConfig = { name, src, subdir ? "" }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit name src;
      dontBuild = true;

      installPhase = ''
        mkdir -p $out/share/${name}
        ${if subdir != "" then
          "cp -r $src/${subdir}/* $out/share/${name}/"
        else
          "cp -r $src/* $out/share/${name}/"
        }
      '';
    };

  # Smart config symlinker - backs up real files/dirs, replaces symlinks
  # Returns shell script snippet for use in wrapper postBuild
  #
  # Example:
  #   smartConfigLink {
  #     from = "${config}/share/foo";
  #     to = "$HOME/.config/foo";
  #   }
  smartConfigLink = { from, to }:
    ''
      # Smart config linking: backup real files, replace symlinks
      if [ -e "${to}" ] && [ ! -L "${to}" ]; then
        # It's a real file/directory, not a symlink - back it up
        backup="${to}.backup.$(date +%Y%m%d-%H%M%S)"
        echo "Backing up existing config to $backup" >&2
        mv "${to}" "$backup"
      fi
      # Create/update symlink (replaces old symlinks, creates new ones)
      ln -sf ${from} "${to}"
    '';

  # Mirrors the files under `from` (a store path) into the writable directory
  # `to`, for tools that keep their own files next to ours there (marketplace
  # skills, user extensions), so a plain symlink won't do. Returns a shell
  # snippet.
  #
  # A manifest of the files it installed (`to`/.dotfiles-managed) lets it
  # delete files that were removed from the repo without touching anything
  # it did not install. Copies are made user-writable: store files are
  # read-only, and read-only copied directories would make every later
  # update fail.
  #
  # Example:
  #   syncManagedDir {
  #     from = "${config}/share/claude/skills";
  #     to = "$HOME/.claude/skills";
  #   }
  syncManagedDir = { from, to }:
    ''
      (
        set -euo pipefail
        src=${lib.escapeShellArg from}
        dst="${to}"
        [ -d "$src" ] || exit 0
        manifest="$dst/.dotfiles-managed"
        mkdir -p "$dst"
        new_list=$(cd "$src" && find . -type f | LC_ALL=C sort)

        # Delete files we installed earlier that are no longer in the repo,
        # then any directories that leaves empty (never above $dst).
        if [ -f "$manifest" ]; then
          LC_ALL=C comm -23 "$manifest" <(printf '%s\n' "$new_list") |
            while IFS= read -r f; do
              [ -n "$f" ] || continue
              rm -f "$dst/$f"
              d=$(dirname "$f")
              while [ "$d" != "." ] && rmdir "$dst/$d" 2>/dev/null; do
                d=$(dirname "$d")
              done
            done
        fi

        # Unlock earlier (possibly read-only) copies, copy, keep them writable.
        find "$src" -mindepth 1 -maxdepth 1 -exec basename {} \; |
          while IFS= read -r e; do
            [ ! -e "$dst/$e" ] || chmod -R u+w "$dst/$e"
          done
        cp -R "$src/." "$dst/"
        find "$src" -mindepth 1 -maxdepth 1 -exec basename {} \; |
          while IFS= read -r e; do chmod -R u+w "$dst/$e"; done

        printf '%s\n' "$new_list" > "$manifest"
      )
    '';

  # Standard meta attributes template for macOS packages
  # Filters out null values automatically
  #
  # Example:
  #   mkMeta {
  #     description = "My awesome tool";
  #     homepage = "https://example.com";
  #     license = lib.licenses.mit;
  #     mainProgram = "mytool";
  #   }
  mkMeta = { description, homepage ? null, license ? null, mainProgram ? null }:
    lib.filterAttrs (_: v: v != null) {
      inherit description;
      platforms = lib.platforms.darwin;
      homepage = homepage;
      license = license;
      mainProgram = mainProgram;
    };

  # Builds a command that installs a per-user LaunchAgent plist into
  # ~/Library/LaunchAgents and (re)loads it in the GUI session. Meant to be
  # exposed as (part of) a package's `activationCommand`.
  #
  # `plist` is the plist text; `@HOME@` in it is replaced with $HOME at apply
  # time, since launchd does not expand `~` and the Nix build has no $HOME.
  #
  # Idempotent: if the rendered plist is identical to the installed one and
  # the agent is already loaded, it is left running untouched (so a
  # long-running daemon is not restarted on every `dotfiles-apply`).
  #
  # Example:
  #   mkLaunchAgentApply {
  #     name = "foo-launchagent-apply";
  #     label = "com.example.foo";
  #     plist = ''<?xml ...>'';
  #   }
  mkLaunchAgentApply = { name, label, plist }:
    let
      plistSrc = pkgs.writeText "${label}.plist" plist;
    in
    pkgs.writeShellScriptBin name ''
      set -euo pipefail

      if [[ "$(uname)" != "Darwin" ]]; then
        echo "[ERROR] ${name} only runs on macOS" >&2
        exit 1
      fi

      readonly LABEL=${lib.escapeShellArg label}
      readonly PLIST_DEST="$HOME/Library/LaunchAgents/$LABEL.plist"
      readonly GUI_DOMAIN="gui/$(id -u)"

      mkdir -p "$HOME/Library/LaunchAgents"

      rendered="$(mktemp)"
      trap 'rm -f "$rendered"' EXIT
      ${pkgs.gnused}/bin/sed "s|@HOME@|$HOME|g" ${plistSrc} > "$rendered"

      if cmp -s "$rendered" "$PLIST_DEST" \
        && launchctl print "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1; then
        echo "[INFO] LaunchAgent $LABEL unchanged and loaded, skipping"
        exit 0
      fi

      echo "[INFO] Installing LaunchAgent to $PLIST_DEST"
      # -f: a prior install may have left a read-only file behind.
      rm -f "$PLIST_DEST"
      cp "$rendered" "$PLIST_DEST"
      chmod 644 "$PLIST_DEST"

      # Unload any previously loaded copy so the new plist takes effect now,
      # rather than only on next login.
      launchctl bootout "$GUI_DOMAIN/$LABEL" 2>/dev/null || true

      echo "[INFO] Bootstrapping LaunchAgent $LABEL"
      launchctl bootstrap "$GUI_DOMAIN" "$PLIST_DEST"
    '';

  # Builds a per-machine `dotfiles-apply` command: upgrades the named
  # profile, then runs every package's `activationCommand` passthru (see
  # packages/macos-defaults/default.nix for the convention). Packages
  # without an activationCommand are skipped.
  #
  # Example:
  #   mkDotfilesApply {
  #     machineName = "aleksandars-mbp";
  #     packages = [ git nvim macos-defaults ... ];
  #   }
  #
  # Also maintains the Nix store at most once per `maintenanceEveryDays`:
  #   1. drops profile generations older than `keepHistoryDays` (newer ones
  #      stay available for `nix profile rollback`)
  #   2. garbage-collects everything no longer referenced
  #   3. deduplicates what is left (`nix store optimise`), which replaces
  #      `auto-optimise-store`: that hard-links during every build and races
  #      on macOS ("create_hard_link: File exists")
  # Each pass walks the whole store, hence not on every run. A failure only
  # warns, and the next run retries.
  mkDotfilesApply = { machineName, packages, maintenanceEveryDays ? 7, keepHistoryDays ? 30 }:
    let
      activationCommands =
        lib.filter (c: c != null && c != "") (map (p: p.activationCommand or null) packages);
    in
    pkgs.writeShellScriptBin "dotfiles-apply" ''
      set -euo pipefail
      echo "[INFO] Upgrading ${machineName} profile..."
      nix profile upgrade ${machineName}
      echo "[INFO] Running activation commands..."
      ${lib.concatMapStringsSep "\n" (c: "echo '[INFO] -> ${c}'\n${c}") activationCommands}

      stamp="''${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/last-store-maintenance"
      if [ -z "$(find "$stamp" -mtime -${toString maintenanceEveryDays} 2>/dev/null)" ]; then
        echo "[INFO] Weekly Nix store maintenance (may take a few minutes)..."
        if nix profile wipe-history --older-than ${toString keepHistoryDays}d \
          && nix store gc \
          && nix store optimise; then
          mkdir -p "$(dirname "$stamp")"
          touch "$stamp"
        else
          echo "[WARN] Nix store maintenance failed; will retry on next run" >&2
        fi
      fi
      echo "[INFO] Sync complete."
    '';
}
