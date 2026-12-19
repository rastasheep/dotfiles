# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is a modular Nix flake-based dotfiles repository for macOS. It provides reproducible configurations for development tools and applications, installed as one Nix profile per machine. It targets Apple Silicon (`aarch64-darwin`) only.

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

`dotfiles-apply` also runs weekly store maintenance (wipe profile history
older than 30 days, `nix store gc`, `nix store optimise`). `auto-optimise-store`
is off in `/etc/nix/nix.conf` on purpose: it races on macOS. A change to
`dotfiles-apply` itself takes effect on the run after the one that installs it.

### Update and Upgrade
```bash
# Update flake inputs and apply (then commit flake.lock)
update-dot

# Same by hand / a single input
nix flake update            # or: nix flake update nixpkgs
dotfiles-apply

# Upgrade Nix itself (CLI + daemon)
upgrade-nix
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
├── flake.nix              # Flake: one package set, shared by packages, machine and checks
├── flake.lock             # Locked dependency versions
├── lib/                   # Shared utilities
│   └── default.nix       # Reusable functions (buildConfig, syncManagedDir, etc.)
├── packages/              # Individual tool packages
│   ├── git/              # Git with custom config
│   ├── nvim/             # Neovim with plugins
│   ├── zsh/              # Zsh with plugins and native prompt
│   ├── scripts/          # Custom shell scripts
│   ├── tuna/             # Bookmarks, leader mode, and window management
│   ├── podman/           # Podman machine + docker CLI/compose/buildx (Docker Desktop replacement)
│   ├── claude-code/      # Claude Code with custom config and ACP adapter
│   ├── pi-coding-agent/  # Pi coding agent with custom config
│   ├── macos-defaults/   # Declarative macOS system defaults
│   └── ...
└── machines/              # Machine-specific bundles
    └── aleksandars-mbp/  # Composes all packages for this machine
```

### Shared Library (lib/default.nix)
All packages use shared utilities to ensure consistency:
- `buildConfig`: Config directory builder (installs to /share/{name})
- `smartConfigLink`: Backup and symlink logic for existing configs
- `syncManagedDir`: Copies config files into a directory the tool also writes to (`~/.claude/skills`, `~/.pi/agent/*`), tracking a `.dotfiles-managed` manifest so files removed from the repo are removed there too, without touching anything else
- `mkMeta`: Standardized meta attributes template
- `mkLaunchAgentApply`: Builds an idempotent command that installs and (re)loads a per-user LaunchAgent
- `mkDotfilesApply`: Builds a machine's `dotfiles-apply` command by collecting `passthru.activationCommand` off its package list; it also runs weekly store maintenance (history wipe, GC, optimise)

### Package Patterns
All packages follow consistent patterns:
- Use `inherit (pkgs) lib;` instead of `with pkgs.lib;`
- Include complete meta attributes (description, homepage, license, platforms)
- Expose unwrapped package via `passthru.unwrapped`
- Use `stdenvNoCC` for pure config packages (no compilation)
- Use shared library utilities where applicable

### Systems
`systems` in `flake.nix` is just `aarch64-darwin`. Most packages are
macOS-specific (LaunchAgents, `defaults`, .app bundles), and pi's
node_modules hash is per-platform, so adding a system means fixing those.

## Configuration Management

### Adding a New Package
1. Create package directory in `packages/`
2. Use shared library utilities from `lib/default.nix`
3. Follow package patterns (inherit lib, complete meta, passthru)
4. If the package writes persistent state that `nix profile upgrade` won't
   re-apply on its own (a LaunchAgent, `defaults write`, etc.) and has no
   other natural trigger, expose `passthru.activationCommand` (see
   `packages/macos-defaults/default.nix`). Skip this if the package already
   self-heals its own config on every invocation and nothing else reads that
   config (see `claude-code`). `zsh` needs one even though its wrapper
   self-heals: the login shell is `/bin/zsh`, which never runs the wrapper.
5. Add it to the `dotfiles` set in `flake.nix` (that also exports it as a
   package)
6. Add `dotfiles.<name>` to the machine bundle in
   `machines/aleksandars-mbp/default.nix` (the machine receives the set, it
   does not import packages itself)
7. Run `nix flake check` to verify (builds the machine bundle)

### Creating a New Machine Bundle
1. Create directory in `machines/` (e.g., `machines/new-machine/`)
2. Create `default.nix` taking `{ pkgs, dotfiles }` that composes
   `dotfiles.*` and upstream packages into a named `packages` list, then build its `dotfiles-apply` command with
   `lib.mkDotfilesApply { machineName = "new-machine"; inherit packages; }`
   and append it to `buildEnv`'s `paths` (see `machines/aleksandars-mbp/default.nix`)
3. Add to `flake.nix` packages output:
   ```nix
   new-machine = import ./machines/new-machine { inherit pkgs dotfiles; };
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
- **git**: Custom config with rebasing, pruning, helpful aliases, LFS support; commits are SSH-signed via 1Password (`op-ssh-sign`). The full config (with ignore and allowed-signers paths) is one file; the wrapper uses it via `GIT_CONFIG_GLOBAL`, and `git-link` (its activationCommand) links `~/.gitconfig` to it so `/usr/bin/git` (Xcode, GUI apps) matches
- **zsh**: Autosuggestions, completions, native prompt with git integration; `zsh-link` (its activationCommand) re-points `~/.zshrc` at the current profile
- **nvim**: Treesitter, LSP, completion, fzf-lua, gitsigns, Flexoki theme
- **scripts**: Custom shell scripts (dev, git-*, gh-*, etc.)
- **podman**: Open-source replacement for Docker Desktop. Ships `podman` plus the Apache-2.0 `docker` CLI, compose and buildx, which talk to the Podman machine through a `podman` docker context, so `docker`/`docker compose`/`dc` work unchanged. `podman-apply` (its activationCommand) links `~/.docker/cli-plugins/docker-{compose,buildx}` to the Nix plugins, creates the VM once (rootful, SELinux labels off so `/var/run/docker.sock` mounts work) and creates the context. The VM is not auto-started: `podman machine start` / `stop`

### GUI Applications
- **tuna**: Bookmarks, leader mode, and window management
- **claude-code**: Claude Code with custom config (settings and CLAUDE.md symlinked, skills synced with `syncManagedDir` on launch); OTEL telemetry env written by `claude-code-env-sync` (its activationCommand) from 1Password to untracked `~/.config/dotfiles/claude-code.env`
- **pi-coding-agent**: Pi coding agent with custom config and subagents (extensions, agents, prompts synced with `syncManagedDir` on launch); node_modules is a fixed-output derivation from `package.json` + `bun.lock` (bump steps in its `default.nix`)
- **macos-defaults**: Declarative macOS system defaults management

### Machine Bundle Includes
The aleksandars-mbp bundle also includes upstream packages:
- Core utilities: coreutils, ripgrep, ast-grep, openssl, tree, wget
- Development: direnv, fzf, container, openvpn, 1password-cli, uv, xcode-build-server
- KiCad (custom package from the upstream .dmg)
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
