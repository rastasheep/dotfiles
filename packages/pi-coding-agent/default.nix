{ pkgs, claudePkgs }:

let
  inherit (pkgs) lib;
  dotfilesLib = import ../../lib { inherit pkgs; };

  piConfig = dotfilesLib.buildConfig {
    name = "pi";
    src = ./config;
  };

  # Version is pinned in package.json; every transitive dependency in bun.lock.
  piVersion = (lib.importJSON ./package.json).dependencies."@earendil-works/pi-coding-agent";

  # node_modules as a fixed-output derivation: allowed to fetch from npm
  # because its result is checked against outputHash, so it is reproducible
  # (and builds under a sandbox). To bump pi:
  #   1. set the version in package.json
  #   2. cd packages/pi-coding-agent && nix run nixpkgs#bun -- install --ignore-scripts
  #      (refreshes bun.lock; then delete the node_modules it created)
  #   3. set outputHash = lib.fakeHash, build, paste the hash nix reports
  # The hash is per-platform (bun only installs optional deps matching the
  # host), so it is valid for aarch64-darwin.
  piDeps = pkgs.stdenvNoCC.mkDerivation {
    pname = "pi-coding-agent-deps";
    version = piVersion;

    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [ ./package.json ./bun.lock ];
    };

    nativeBuildInputs = [ pkgs.bun ];

    dontConfigure = true;
    # Fixup would patch shebangs to /nix/store paths, and a fixed-output
    # derivation must not reference other store paths.
    dontFixup = true;

    SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    impureEnvVars = lib.fetchers.proxyImpureEnvVars;

    buildPhase = ''
      runHook preBuild
      export HOME=$TMPDIR
      # --ignore-scripts: bun blocks these packages' lifecycle scripts by
      # default anyway (none are in its trusted list); this makes it explicit.
      bun install --frozen-lockfile --ignore-scripts --no-progress
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -R node_modules $out/
      runHook postInstall
    '';

    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = "sha256-Gsr5EBfxQt/Jpv6N7TrHTkmVzxwpAkXjk9zAWSEVNZY=";
  };

  piPackage = pkgs.runCommand "pi-coding-agent-${piVersion}"
    {
      nativeBuildInputs = [ pkgs.makeWrapper ];
      version = piVersion;
      meta = {
        description = "Pi - minimal terminal coding harness";
        homepage = "https://github.com/earendil-works/pi-mono";
        platforms = lib.platforms.unix;
      };
    }
    ''
      makeWrapper ${pkgs.bun}/bin/bun $out/bin/pi \
        --set NODE_PATH "${piDeps}/node_modules" \
        --add-flags "${piDeps}/node_modules/@earendil-works/pi-coding-agent/dist/cli.js"
    '';

  # Config sync, run on every launch
  commonSetup = ''
    set -euo pipefail

    # Add bun to PATH
    export PATH="${lib.makeBinPath [ pkgs.bun ]}:$PATH"

    # Ensure ~/.pi/agent directory exists as a writable directory
    mkdir -p "$HOME/.pi/agent"

    # Link AGENTS.md (only if it doesn't exist or is a symlink)
    if [ ! -e "$HOME/.pi/agent/AGENTS.md" ] || [ -L "$HOME/.pi/agent/AGENTS.md" ]; then
      ln -sf "${piConfig}/share/pi/agent/AGENTS.md" "$HOME/.pi/agent/AGENTS.md"
    fi

    # Sync extensions, agent definitions and workflow prompts next to the
    # user's own; files removed from the repo are removed here too (see
    # lib.syncManagedDir)
    ${dotfilesLib.syncManagedDir {
      from = "${piConfig}/share/pi/extensions";
      to = "$HOME/.pi/agent/extensions";
    }}
    ${dotfilesLib.syncManagedDir {
      from = "${piConfig}/share/pi/agent/agents";
      to = "$HOME/.pi/agent/agents";
    }}
    ${dotfilesLib.syncManagedDir {
      from = "${piConfig}/share/pi/prompts";
      to = "$HOME/.pi/agent/prompts";
    }}
  '';

  # Provider and API key are set up interactively inside pi
  piWrapper = pkgs.writeShellScriptBin "pi" ''
    ${commonSetup}

    exec ${piPackage}/bin/pi "$@"
  '';
in
pkgs.buildEnv {
  name = "pi-coding-agent-configured";
  paths = [
    piWrapper
    piConfig
  ];
  pathsToLink = [ "/bin" "/share" ];

  passthru = {
    unwrapped = piPackage;
    version = piPackage.version or "unknown";
  };

  meta = {
    description = "Pi coding agent with custom config";
    homepage = "https://github.com/earendil-works/pi-mono";
    platforms = lib.platforms.unix;
    mainProgram = "pi";
  };
}
