{
  description = "Modular Nix dotfiles for macOS";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";

    # Override all flake inputs to use our system nixpkgs
    # This ensures consistent library versions across all packages
    noctalia = {
      url = "github:noctalia-dev/noctalia-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mango = {
      url = "github:DreamMaoMao/mango";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, flake-utils, noctalia, mango, ... }:
    {
      # NixOS system configurations
      nixosConfigurations.nixos-utm = nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        specialArgs = { inherit noctalia mango; };
        modules = [ ./machines/nixos-utm/configuration.nix ];
      };
    }
    //
    # User packages (multi-system)
    flake-utils.lib.eachDefaultSystem (system:
      let
        # Main package set with unfree packages enabled
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };

        # Separate pkgs instance for Claude Code
        # Allows pinning different nixpkgs version for Claude Code if needed in future
        # Currently uses same nixpkgs but kept separate for flexibility
        claudePkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };

        # Import custom packages once, reuse everywhere (DRY principle)
        # This eliminates duplication and ensures packages are evaluated only once
        git = import ./packages/git { inherit pkgs; };
        scripts = import ./packages/scripts { inherit pkgs; configuredGit = git; };
        tmux = import ./packages/tmux { inherit pkgs; };
        zsh = import ./packages/zsh { inherit pkgs; };
        nvim = import ./packages/nvim { inherit pkgs; };
        helix = import ./packages/helix { inherit pkgs; };
        dircolors = import ./packages/dircolors { inherit pkgs; };

        ghostty = import ./packages/ghostty { inherit pkgs; };
        claude-code = import ./packages/claude-code { inherit pkgs claudePkgs; };
        pi-coding-agent = import ./packages/pi-coding-agent { inherit pkgs claudePkgs; };
        macos-defaults = import ./packages/macos-defaults { inherit pkgs; };
        tuna = import ./packages/tuna { inherit pkgs; };
        podman = import ./packages/podman { inherit pkgs; };
        xcode-build-server = import ./packages/xcode-build-server { inherit pkgs; };

        # Custom builds (optional - commented out by default)
        # blender = import ./packages/blender { inherit pkgs; };
        kicad = import ./packages/kicad { inherit (pkgs) lib stdenvNoCC fetchurl undmg; };
      in
      {
        # Individual tool packages - can be run with 'nix run .#<tool>'
        packages = {
          # Core CLI tools with custom config
          inherit scripts git tmux zsh nvim helix dircolors;

          # GUI apps and utilities
          inherit ghostty claude-code pi-coding-agent macos-defaults tuna podman;

          # Dev tooling
          inherit xcode-build-server;

          # Custom builds (uncomment in let block above to enable)
          # inherit blender;
          inherit kicad;

          # Machine-specific bundles
          aleksandars-mbp = import ./machines/aleksandars-mbp { inherit pkgs claudePkgs; };

          # Convenience: all core CLI tools bundle (no machine-specific apps)
          default = pkgs.buildEnv {
            name = "dotfiles-core";
            paths = [ scripts git tmux zsh nvim helix dircolors ];
            pathsToLink = [ "/bin" "/share" "/etc" ];
          };
        };

        # Checks - verify packages build correctly
        checks = {
          # Verify all core packages build
          all-packages = pkgs.buildEnv {
            name = "all-packages-check";
            paths = [
              scripts git tmux zsh nvim helix dircolors
              ghostty claude-code pi-coding-agent macos-defaults tuna podman
              xcode-build-server
            ];
            pathsToLink = [ "/bin" "/share" "/etc" "/Applications" ];
          };

          # Verify machine bundle builds
          machine-bundle = import ./machines/aleksandars-mbp { inherit pkgs claudePkgs; };

          # Verify lib exports the expected functions. Checked at eval time
          # rather than by running nix-instantiate inside a builder: on
          # unsandboxed macOS builds that inner nix connects to the system
          # daemon as a build user, which newer daemons drop.
          lib-check =
            let
              dotfilesLib = import ./lib { inherit pkgs; };
              expected = [ "wrapWithConfig" "buildConfig" "smartConfigLink" "mkMeta" "mkDotfilesApply" "mkLaunchAgentApply" ];
              missing = builtins.filter (name: !(dotfilesLib ? ${name})) expected;
            in
            assert pkgs.lib.assertMsg (missing == [ ]) "lib is missing: ${toString missing}";
            pkgs.runCommand "lib-check" { } "touch $out";
        };
      }
    );
}
