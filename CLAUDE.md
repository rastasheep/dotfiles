# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is a modular Nix flake-based dotfiles repository for macOS. It provides portable, reproducible configurations for development tools and applications. The repository uses Nix flakes with multi-system support and follows modern Nix best practices.

## Core Commands

### Apply Configuration Changes
```bash
# Upgrade the profile AND re-run every package's post-upgrade activation
# step (LaunchAgents, `defaults write`, etc. - see mkDotfilesApply below)
dotfiles-apply

# Equivalent to just the upgrade half, without activation
nix profile upgrade aleksandars-mbp

# Or rebuild from source
cd ~/src/github.com/rastasheep/dotfiles
nix profile install .#aleksandars-mbp --priority 5
```

### Update and Upgrade
```bash
# Update flake inputs (nixpkgs, flake-utils)
nix flake update

# Upgrade specific input
nix flake lock --update-input nixpkgs
```

### Validation and Testing
```bash
# Run all checks
nix flake check

# Show flake structure
nix flake show

# Build specific package
nix build .#git

# Test package without installing
nix run .#nvim

# Access unwrapped package
nix run .#git.unwrapped status

# Check version
nix eval .#git.version
```

## Architecture

### Repository Structure
```
.
├── flake.nix              # Main flake with multi-system support
├── flake.lock             # Locked dependency versions
├── lib/                   # Shared utilities
│   └── default.nix       # Reusable functions (wrapWithConfig, buildConfig, etc.)
├── packages/              # Individual tool packages
│   ├── git/              # Git with custom config
│   ├── tmux/             # Tmux with custom config
│   ├── nvim/             # Neovim with plugins
│   ├── zsh/              # Zsh with plugins and native prompt
│   ├── helix/            # Helix editor
│   ├── scripts/          # Custom shell scripts
│   ├── ghostty/          # Terminal emulator
│   ├── tuna/             # Bookmarks, leader mode, and window management
│   ├── rift/             # Rift tiling window manager (release binary + LaunchAgent)
│   ├── podman/           # Podman machine + docker CLI/compose/buildx (Docker Desktop replacement)
│   ├── claude-code/      # Claude Code with custom config and ACP adapter
│   ├── pi-coding-agent/  # Pi coding agent with custom config
│   ├── macos-defaults/   # Declarative macOS system defaults
│   ├── dircolors/        # GNU dircolors configuration
│   └── ...
└── machines/              # Machine-specific bundles
    └── aleksandars-mbp/  # Composes all packages for this machine
```

### Shared Library (lib/default.nix)
All packages use shared utilities to ensure consistency:
- `wrapWithConfig`: Standard CLI wrapper with env var config
- `buildConfig`: Config directory builder (installs to /share/{name})
- `smartConfigLink`: Backup and symlink logic for existing configs
- `mkMeta`: Standardized meta attributes template
- `mkLaunchAgentApply`: Builds an idempotent command that installs and (re)loads a per-user LaunchAgent
- `mkDotfilesApply`: Builds a machine's `dotfiles-apply` command by collecting `passthru.activationCommand` off its package list

### Package Patterns
All packages follow consistent patterns:
- Use `inherit (pkgs) lib;` instead of `with pkgs.lib;`
- Include complete meta attributes (description, homepage, license, platforms)
- Expose unwrapped package via `passthru.unwrapped`
- Use `stdenvNoCC` for pure config packages (no compilation)
- Use shared library utilities where applicable

### Multi-System Support
The flake supports multiple systems via flake-utils:
- `aarch64-darwin` (Apple Silicon Macs)
- `x86_64-darwin` (Intel Macs)
- `aarch64-linux` (ARM Linux)
- `x86_64-linux` (x86 Linux)

## Configuration Management

### Adding a New Package
1. Create package directory in `packages/`
2. Use shared library utilities from `lib/default.nix`
3. Follow package patterns (inherit lib, complete meta, passthru)
4. If the package writes persistent state that `nix profile upgrade` won't
   re-apply on its own (a LaunchAgent, `defaults write`, etc.) and has no
   other natural trigger, expose `passthru.activationCommand` (see
   `packages/macos-defaults/default.nix`). Skip this if the package already
   self-heals its own config on every invocation (see `claude-code`, `zsh`).
5. Add package import to `flake.nix` let block
6. Export in `packages` output
7. Add to machine bundle in `machines/aleksandars-mbp/default.nix`
8. Run `nix flake check` to verify

### Creating a New Machine Bundle
1. Create directory in `machines/` (e.g., `machines/new-machine/`)
2. Create `default.nix` that imports and composes packages into a named
   `packages` list, then build its `dotfiles-apply` command with
   `lib.mkDotfilesApply { machineName = "new-machine"; inherit packages; }`
   and append it to `buildEnv`'s `paths` (see `machines/aleksandars-mbp/default.nix`)
3. Add to `flake.nix` packages output:
   ```nix
   new-machine = import ./machines/new-machine { inherit pkgs claudePkgs; };
   ```
4. Install with: `nix profile install .#new-machine`
5. Update later with: `dotfiles-apply`

### Modifying Existing Packages
1. Edit package in `packages/{name}/default.nix`
2. Run `nix build .#{name} --dry-run` to verify
3. Test with `nix run .#{name}`
4. Run `nix flake check` before committing

## Key Packages Configured

### CLI Tools
- **git**: Custom config with rebasing, pruning, helpful aliases, LFS support
- **tmux**: Vi key bindings, custom prefix, status bar configuration
- **zsh**: Autosuggestions, completions, native prompt with git integration
- **nvim**: Treesitter, LSP, completion, fzf-lua, gitsigns, Flexoki theme
- **helix**: Modern text editor with custom configuration
- **scripts**: Custom shell scripts (dev, git-*, gh-*, etc.)
- **dircolors**: GNU dircolors configuration for colorized ls output
- **podman**: Open-source replacement for Docker Desktop. Ships `podman` plus the Apache-2.0 `docker` CLI, compose and buildx, which talk to the Podman machine through a `podman` docker context, so `docker`/`docker compose`/`dc` work unchanged. `podman-apply` (its activationCommand) links `~/.docker/cli-plugins/docker-{compose,buildx}` to the Nix plugins, creates the VM once (rootful, SELinux labels off so `/var/run/docker.sock` mounts work) and creates the context. The VM is not auto-started: `podman machine start` / `stop`

### GUI Applications
- **ghostty**: Terminal emulator with Flexoki theme
- **tuna**: Bookmarks, leader mode, and window management
- **rift**: Tiling window manager; `rift-apply` (its activationCommand) installs the LaunchAgent and seeds `~/.config/rift/config.toml` only if missing (config stays writable for hot reload / Settings window; copy back to `packages/rift/config/` to commit). `rift`/`rift-cli` on PATH are wrappers whose `service` subcommand drives the managed LaunchAgent via launchctl - upstream's `service` rewrites the plist with a different binary path, which re-triggers the Accessibility prompt
- **claude-code**: Claude Code with custom config; OTEL telemetry env written by `claude-code-env-sync` (its activationCommand) from 1Password to untracked `~/.config/dotfiles/claude-code.env`
- **pi-coding-agent**: Pi coding agent with custom config and subagents
- **macos-defaults**: Declarative macOS system defaults management

### Machine Bundle Includes
The aleksandars-mbp bundle also includes upstream packages:
- Core utilities: coreutils, ripgrep, openssl, tree, wget
- Development: direnv, fzf, container, openvpn, 1password-cli
- GUI apps: slack

## Best Practices

### Nix Code Style
- Use `inherit (pkgs) lib;` instead of `with pkgs.lib;`
- Add complete meta attributes to all packages
- Use `stdenvNoCC` for pure config packages
- Add `passthru.unwrapped` to wrapped packages
- Use shared library utilities where applicable

### Package Development
- Test with `nix build .#{name} --dry-run` before committing
- Run `nix flake check` to validate all packages build
- Use `nix run .#{name}` to test package functionality
- Check `nix flake show` to verify package exports

### Commit Messages
- Use conventional commit format (feat:, fix:, refactor:, docs:)
- Include what changed and why
- Reference specific files when relevant
