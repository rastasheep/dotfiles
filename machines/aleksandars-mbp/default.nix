{ pkgs, claudePkgs }:

# Machine-specific bundle for aleksandars-mbp
# Composes custom configured packages with upstream packages

let
  inherit (pkgs) lib;

  # Import custom packages
  git = import ../../packages/git { inherit pkgs; };
  tmux = import ../../packages/tmux { inherit pkgs; };
  zsh = import ../../packages/zsh { inherit pkgs; };
  nvim = import ../../packages/nvim { inherit pkgs; };
  helix = import ../../packages/helix { inherit pkgs; };
  dircolors = import ../../packages/dircolors { inherit pkgs; };
  ghostty = import ../../packages/ghostty { inherit pkgs; };
  claude-code = import ../../packages/claude-code { inherit pkgs claudePkgs; };
  pi-coding-agent = import ../../packages/pi-coding-agent { inherit pkgs claudePkgs; };
  macos-defaults = import ../../packages/macos-defaults { inherit pkgs; };
  tuna = import ../../packages/tuna { inherit pkgs; };
  rift = import ../../packages/rift { inherit pkgs; };
  podman = import ../../packages/podman { inherit pkgs; };
  kicad = import ../../packages/kicad { inherit (pkgs) lib stdenvNoCC fetchurl undmg; };
  xcode-build-server = import ../../packages/xcode-build-server { inherit pkgs; };

  # Scripts uses configured git
  scripts = import ../../packages/scripts {
    inherit pkgs;
    configuredGit = git;
  };

  dotfilesLib = import ../../lib { inherit pkgs; };

  packages = [
    # Custom configured packages
    scripts
    git
    tmux
    zsh
    nvim
    helix
    dircolors
    ghostty
    claude-code
    pi-coding-agent
    macos-defaults
    tuna
    rift
    podman
    kicad
    xcode-build-server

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
