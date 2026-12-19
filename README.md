# Dotfiles

Nix-based dotfiles for Apple Silicon Macs, with individual tool wrappers.

## Features

- **Shell**: Zsh with native prompt and git integration
- **Editor**: Neovim with LSP, Treesitter, and completion
- **Window Management**: [Tuna](https://tuna.voidstern.sc) for bookmarks, leader mode, and window management
- **Development**: Claude Code, pi coding agent, direnv, fzf, ripgrep
- **Git**: Modern config with rebasing, pruning, helpful aliases, and 1Password SSH commit signing
- **Containers**: Podman with the Docker CLI, compose and buildx (Docker Desktop replacement)
- **Portable**: Run tools on any Nix-enabled Apple Silicon Mac without installation

## Quick Start

### Option 1: Run Individual Tools (No Installation)
```bash
# Run neovim with your config
nix run github:rastasheep/dotfiles#nvim

# Run git, or any other tool
nix run github:rastasheep/dotfiles#git status

# Run from local checkout
cd ~/src/github.com/rastasheep/dotfiles
nix run .#nvim
```

### Option 2: Install Everything
```bash
# Install all tools to your profile
nix profile install github:rastasheep/dotfiles

# Or from local checkout
cd ~/src/github.com/rastasheep/dotfiles
nix profile install .#default

# Update later
nix profile upgrade '.*dotfiles.*'
```

### Option 3: Install Individual Tools
```bash
# Cherry-pick the tools you want
nix profile install github:rastasheep/dotfiles#{nvim,git,scripts}
```

### Option 4: Machine-Specific Bundle
```bash
# Install complete machine-specific bundle
cd ~/src/github.com/rastasheep/dotfiles
nix profile install .#aleksandars-mbp

# Update later: upgrades the profile, then re-runs every package's
# post-upgrade activation step (see "Activation Commands" below)
dotfiles-apply

# Update flake inputs and apply in one go (then commit flake.lock)
update-dot
```

## Structure

```
.
├── flake.nix                    # Flake: one package set (aarch64-darwin)
├── flake.lock                   # Locked dependency versions
├── lib/                         # Shared utilities and helpers
│   └── default.nix             # Reusable functions (buildConfig, syncManagedDir, etc.)
├── packages/                    # All tool and app packages (CLI + GUI)
│   ├── nvim/                   # Neovim with plugins and config
│   ├── git/                    # Git with custom config
│   ├── zsh/                    # Zsh with plugins and config
│   ├── scripts/                # Custom scripts (dev, git-*, etc.)
│   ├── claude-code/            # Claude with config + local env
│   ├── pi-coding-agent/        # Pi coding agent with config
│   ├── podman/                 # Podman + Docker CLI/compose/buildx
│   ├── tuna/                   # Tuna config
│   ├── macos-defaults/         # macOS system defaults management
│   ├── xcode-build-server/     # sourcekit-lsp bridge for Xcode projects
│   └── kicad/                  # KiCad from the upstream .dmg
└── machines/                    # Machine-specific bundles
    └── aleksandars-mbp/        # Composes tools + apps for this machine
```

## Available Packages

All packages are exposed individually and can be run or installed standalone.

### CLI Tools
- `nvim` - Neovim with plugins (treesitter, gitsigns, fzf-lua) and custom config
- `git` - Git with custom config and aliases
- `zsh` - Zsh with plugins (autosuggestions, completions) and native prompt
- `scripts` - Custom shell scripts (dev, git-*, gh-*, update-dot, upgrade-nix, etc.)
- `xcode-build-server` - Build Server Protocol bridge for sourcekit-lsp

### GUI Apps & Utilities
- `tuna` - Tuna for bookmarks, leader mode, and window management
- `claude-code` - Claude Code with custom settings (telemetry env written by `dotfiles-apply` from 1Password to
  `~/.config/dotfiles/claude-code.env`), and
  `claude-agent-acp` (its ACP adapter, running that same configured Claude) for editors
- `pi-coding-agent` - Pi coding agent with custom config
- `macos-defaults` - Declarative macOS system defaults management
- `podman` - Podman with the Docker CLI, compose and buildx wired to the Podman machine
- `kicad` - KiCad from the upstream .dmg (3D models and demos stripped)

**Note:** Common tools like `fzf`, `direnv`, and `1password-cli` are included directly in the machine bundle without custom wrappers.

### Machine Bundles
Pre-configured bundles for specific machines:

- `aleksandars-mbp` - Complete setup with all CLI tools + GUI apps
- `default` - Core CLI tools only (no GUI apps)

## Architecture & Features

### Systems
Only `aarch64-darwin` (Apple Silicon). Most packages are macOS-specific
(LaunchAgents, `defaults`, .app bundles), and pi's node_modules hash is
per-platform.

### Shared Library
All packages use shared utilities from `lib/default.nix`:
- `buildConfig`: Config directory builder
- `smartConfigLink`: Backup and symlink logic
- `syncManagedDir`: Copies config into a directory the tool also writes to, removing files deleted from the repo (manifest-tracked)
- `mkMeta`: Standardized meta attributes
- `mkLaunchAgentApply`: Idempotent per-user LaunchAgent installer
- `mkDotfilesApply`: Builds a machine's `dotfiles-apply` command from its package list, including weekly store maintenance

This ensures consistency and reduces code duplication across all packages.

### Package Passthru
All wrapped packages expose the underlying package via `passthru.unwrapped`:
```bash
# Run with your config
nix run .#git status

# Run without your config (unwrapped)
nix run .#git.unwrapped status

# Check version
nix eval .#git.version
```

### Activation Commands
`nix profile upgrade` only swaps store paths onto `$PATH` — it never runs anything. Packages that write persistent state Nix itself won't touch again (a LaunchAgent, a `defaults write` setting) expose `passthru.activationCommand`, a string naming the command(s) to re-run after every upgrade (see `packages/macos-defaults/default.nix`). A machine bundle collects these automatically via `lib.mkDotfilesApply` into its `dotfiles-apply` command — no per-package wiring needed elsewhere. This is *not* for config that's already self-healing on every invocation and read by nothing else (e.g. `claude`/`pi` re-sync their own `$HOME` config on each run). `zsh` and `git` do need one: `/bin/zsh` and `/usr/bin/git` read `~/.zshrc` / `~/.gitconfig` without ever running the Nix wrappers.

`dotfiles-apply` also does weekly Nix store maintenance: it wipes profile history older than 30 days, garbage-collects, and deduplicates the store (`nix store optimise`, used instead of `auto-optimise-store`, which races on macOS).

### Flake Checks
Validate packages build correctly:
```bash
# Run all checks
nix flake check

# View available checks
nix flake show | grep checks

# Run specific check
nix build .#checks.aarch64-darwin.machine-bundle
```

## Development

### Adding a New Package
1. Create package directory in `packages/`
2. Use shared library utilities from `lib/default.nix`
3. Add it to the `dotfiles` set in `flake.nix` (that also exports it)
4. Add `dotfiles.<name>` to `machines/aleksandars-mbp/default.nix`
5. Run `nix flake check` to verify

### Best Practices
- Use `inherit (pkgs) lib;` instead of `with pkgs.lib;`
- Add complete meta attributes (description, homepage, license, platforms)
- Add `passthru.unwrapped` for wrapped packages
- Use shared library utilities where applicable
- Use `stdenvNoCC` for pure config packages

## References

- [Nix flakes](https://nixos.wiki/wiki/Flakes)
- [Nix packages manual](https://nixos.org/manual/nixpkgs/stable/)
