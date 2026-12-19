{
  description = "Modular Nix dotfiles for macOS";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      # Apple Silicon only: most packages are macOS-specific (LaunchAgents,
      # `defaults`, .app bundles) and pi's node_modules hash is per-platform.
      # Add a system here (and fix what breaks) before using another machine.
      systems = [ "aarch64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      # Everything is built from one package set per system; the machine
      # bundle, the exported packages and the checks all reuse it.
      mkOutputs = system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };

          git = import ./packages/git { inherit pkgs; };

          # Packages with custom config, each runnable with `nix run .#<name>`
          dotfiles = {
            inherit git;
            scripts = import ./packages/scripts { inherit pkgs; configuredGit = git; };
            zsh = import ./packages/zsh { inherit pkgs; };
            nvim = import ./packages/nvim { inherit pkgs; };
            claude-code = import ./packages/claude-code { inherit pkgs; };
            pi-coding-agent = import ./packages/pi-coding-agent { inherit pkgs; };
            macos-defaults = import ./packages/macos-defaults { inherit pkgs; };
            tuna = import ./packages/tuna { inherit pkgs; };
            podman = import ./packages/podman { inherit pkgs; };
            xcode-build-server = import ./packages/xcode-build-server { inherit pkgs; };
            kicad = pkgs.callPackage ./packages/kicad { };
          };

          aleksandars-mbp = import ./machines/aleksandars-mbp { inherit pkgs dotfiles; };
        in
        {
          packages = dotfiles // {
            inherit aleksandars-mbp;

            # Core CLI tools only (no machine-specific apps)
            default = pkgs.buildEnv {
              name = "dotfiles-core";
              paths = with dotfiles; [ scripts git zsh nvim ];
              pathsToLink = [ "/bin" "/share" "/etc" ];
            };
          };

          checks = {
            # Builds every package above, plus the upstream ones the machine adds
            machine-bundle = aleksandars-mbp;

            # Verify lib exports the expected functions. Checked at eval time
            # rather than by running nix-instantiate inside a builder: on
            # unsandboxed macOS builds that inner nix connects to the system
            # daemon as a build user, which newer daemons drop.
            lib-check =
              let
                dotfilesLib = import ./lib { inherit pkgs; };
                expected = [ "buildConfig" "smartConfigLink" "syncManagedDir" "mkMeta" "mkDotfilesApply" "mkLaunchAgentApply" ];
                missing = builtins.filter (name: !(dotfilesLib ? ${name})) expected;
              in
              assert pkgs.lib.assertMsg (missing == [ ]) "lib is missing: ${toString missing}";
              pkgs.runCommand "lib-check" { } "touch $out";
          };
        };
      perSystem = forAllSystems mkOutputs;
    in
    {
      packages = nixpkgs.lib.mapAttrs (_: o: o.packages) perSystem;
      checks = nixpkgs.lib.mapAttrs (_: o: o.checks) perSystem;
    };
}
