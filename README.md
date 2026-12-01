# terminal-conf

One-command terminal setup for macOS and Linux (Debian/Ubuntu, Fedora, Arch, openSUSE).

```sh
git clone <this repo> ~/terminal-conf && cd ~/terminal-conf
./install.sh              # everything
./install.sh --no-kitty   # headless server
./install.sh --links-only # only re-link configs
```

## What it installs
- **Homebrew** (also on Linux) so tool versions match across machines
- **CLI tools:** git, zsh, neovim, eza, fd, fzf, zoxide, ripgrep, lazygit, gh, tree-sitter-cli, node
- **kitty** terminal (brew cask on macOS, official installer into `~/.local/kitty.app` on Linux)
- **zsh** set as login shell

## What it links (existing files are moved to `~/.terminal-conf-backup/<timestamp>/`)
| repo                | target                         |
|---------------------|--------------------------------|
| `zsh/.zshrc`        | `~/.zshrc`                     |
| `git/.gitconfig`    | `~/.gitconfig`                 |
| `kitty/kitty.conf`  | `~/.config/kitty/kitty.conf`   |
| `nvim/` (LazyVim)   | `~/.config/nvim`               |

Neovim plugins are installed at the versions pinned in `nvim/lazy-lock.json`.

## Per-machine files (not tracked)
- `~/.zshrc.local`: sourced at the end of `.zshrc`. See `zsh/zshrc.local.example`.
- `~/.gitconfig.local`: generated with the 1Password `op-ssh-sign` path for this OS,
  or with commit signing turned off if 1Password isn't installed.
- `~/.config/kitty/current-theme.conf`: written by `kitty +kitten themes`.
