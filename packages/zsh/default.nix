{ pkgs }:

let
  inherit (pkgs) lib;
  dotfilesLib = import ../../lib { inherit pkgs; };

  zshConfig = dotfilesLib.buildConfig {
    name = "zsh";
    src = ./.;
  };

  linkZshrc = dotfilesLib.smartConfigLink {
    from = "${zshConfig}/share/zsh/zshrc";
    to = "$HOME/.zshrc";
  };

  # Wrapper script that handles zshrc symlinking
  zshWrapper = pkgs.writeShellScriptBin "zsh" ''
    # Set up ~/.zshrc symlink automatically
    ${linkZshrc}

    # Execute the real zsh binary
    exec ${pkgs.zsh}/bin/zsh "$@"
  '';

  # The login shell is /bin/zsh, which reads ~/.zshrc but never runs the
  # wrapper above, so dotfiles-apply re-points the link after each upgrade
  # (otherwise it goes stale, and dangles once old generations are GC'd).
  zshLink = pkgs.writeShellScriptBin "zsh-link" ''
    set -euo pipefail
    ${linkZshrc}
    echo "[INFO] ~/.zshrc -> ${zshConfig}/share/zsh/zshrc"
  '';
in
pkgs.buildEnv {
  name = "zsh-configured";
  paths = [
    zshWrapper
    zshLink
    pkgs.zsh-autosuggestions
    pkgs.zsh-completions
    zshConfig
  ];
  pathsToLink = [ "/bin" "/share" ];

  passthru = {
    unwrapped = pkgs.zsh;
    version = pkgs.zsh.version;
    # Consumed by lib.mkDotfilesApply.
    activationCommand = "zsh-link";
  };

  meta = {
    description = "Zsh with custom configuration and plugins";
    homepage = "https://www.zsh.org/";
    license = lib.licenses.mit;
    platforms = lib.platforms.darwin;
  };
}
