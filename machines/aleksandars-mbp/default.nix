{ pkgs, dotfiles }:

# Machine-specific bundle for aleksandars-mbp
# Composes the custom configured packages (built once in flake.nix and passed
# in as `dotfiles`) with upstream packages

let
  inherit (pkgs) lib;

  dotfilesLib = import ../../lib { inherit pkgs; };

  packages = [
    # Custom configured packages
    dotfiles.scripts
    dotfiles.git
    dotfiles.zsh
    dotfiles.nvim
    dotfiles.claude-code
    dotfiles.pi-coding-agent
    dotfiles.macos-defaults
    dotfiles.tuna
    dotfiles.podman
    dotfiles.kicad
    dotfiles.xcode-build-server

    # Upstream packages (from nixpkgs)
    pkgs.coreutils
    pkgs.ripgrep
    pkgs.ast-grep
    pkgs.openssl
    pkgs.tree
    pkgs.wget
    pkgs.direnv
    pkgs.fzf
    pkgs._1password-cli
    pkgs.container
    pkgs.openvpn
    pkgs.slack
    pkgs.uv
  ];

  dotfilesApply = dotfilesLib.mkDotfilesApply {
    machineName = "aleksandars-mbp";
    inherit packages;
  };

in
pkgs.buildEnv {
  name = "aleksandars-mbp";

  paths = packages ++ [ dotfilesApply ];

  pathsToLink = [ "/bin" "/share" "/etc" "/Applications" ];

  meta = {
    description = "Complete dotfiles bundle for aleksandars-mbp";
    platforms = lib.platforms.darwin;
    maintainers = [ ];
  };
}
