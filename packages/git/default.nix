{ pkgs }:

let
  inherit (pkgs) lib;
  dotfilesLib = import ../../lib { inherit pkgs; };

  # The complete global config: gitconfig plus the store paths of the ignore
  # and allowed-signers files, so one file works for every git on the system.
  config = pkgs.writeText "gitconfig" ''
    ${builtins.readFile ./gitconfig}
    [core]
        excludesFile = ${./gitignore}

    [gpg "ssh"]
        allowedSignersFile = ${./allowed_signers}
  '';

  # Stable through upgrades, so ~/.gitconfig never needs re-pointing.
  profileConfig = "$HOME/.nix-profile/share/dotfiles/git/config";

  # The wrapper below ignores ~/.gitconfig (GIT_CONFIG_GLOBAL), but
  # /usr/bin/git (Xcode, GUI apps) reads it: link it to the same config so
  # every git has the same identity, aliases and signing.
  gitLink = pkgs.writeShellScriptBin "git-link" ''
    set -euo pipefail
    ${dotfilesLib.smartConfigLink {
      from = profileConfig;
      to = "$HOME/.gitconfig";
    }}
    echo "[INFO] ~/.gitconfig -> ${profileConfig}"
  '';
in
pkgs.symlinkJoin {
  name = "git-configured";
  paths = [ pkgs.git pkgs.git-lfs gitLink ];
  buildInputs = [ pkgs.makeWrapper ];

  postBuild = ''
    mkdir -p $out/share/dotfiles/git
    ln -s ${config} $out/share/dotfiles/git/config

    wrapProgram $out/bin/git \
      --set GIT_CONFIG_GLOBAL ${config} \
      --set GIT_CONFIG_SYSTEM /dev/null
  '';

  passthru = {
    unwrapped = pkgs.git;
    version = pkgs.git.version;
    # Consumed by lib.mkDotfilesApply.
    activationCommand = "git-link";
  };

  meta = {
    description = "Git with custom configuration";
    homepage = "https://git-scm.com/";
    license = lib.licenses.gpl2;
    platforms = lib.platforms.darwin;
  };
}
