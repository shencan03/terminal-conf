#!/usr/bin/env bash
# Sets up the terminal environment (zsh, kitty, neovim/LazyVim, git, CLI tools)
# on macOS or Linux. Safe to re-run: existing files are backed up, not deleted.
#
#   ./install.sh              full install
#   ./install.sh --no-kitty   skip the kitty terminal (e.g. headless servers)
#   ./install.sh --no-1password skip the 1Password app (SSH agent + git signing)
#   ./install.sh --links-only only (re)link the config files
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP="$HOME/.terminal-conf-backup/$(date +%Y%m%d-%H%M%S)"
OS="$(uname -s)"
WITH_KITTY=1
WITH_1PASSWORD=1
LINKS_ONLY=0
BACKED_UP=0
for arg in "$@"; do
  case "$arg" in
    --no-kitty) WITH_KITTY=0 ;;
    --no-1password) WITH_1PASSWORD=0 ;;
    --links-only) LINKS_ONLY=1 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

BREW_PACKAGES=(
  git zsh neovim eza fd fzf zoxide ripgrep lazygit gh tree-sitter-cli node
)

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarn:\033[0m %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo"

# ---------------------------------------------------------------- prerequisites
linux_prereqs() {
  say "Installing base packages (compiler, curl, git, zsh)"
  if have apt-get; then
    $SUDO apt-get update -y
    $SUDO apt-get install -y build-essential procps curl file git zsh unzip
  elif have dnf; then
    $SUDO dnf install -y gcc gcc-c++ make procps-ng curl file git zsh unzip
  elif have pacman; then
    $SUDO pacman -Sy --needed --noconfirm base-devel procps-ng curl file git zsh unzip
  elif have zypper; then
    $SUDO zypper install -y -t pattern devel_basis
    $SUDO zypper install -y procps curl file git zsh unzip
  else
    warn "Unknown package manager; make sure gcc, make, curl, git, zsh are installed."
  fi
}

load_brew() {
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew \
           /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew"; do
    if [ -x "$b" ]; then eval "$("$b" shellenv)"; return 0; fi
  done
  return 1
}

install_brew() {
  if load_brew; then say "Homebrew already installed"; return; fi
  if [ "$OS" = Linux ] && [ "$(id -u)" -eq 0 ]; then
    echo "Homebrew refuses to run as root. Re-run this script as a normal user with sudo rights." >&2
    exit 1
  fi
  say "Installing Homebrew"
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  load_brew || { echo "Homebrew install failed" >&2; exit 1; }
}

install_packages() {
  say "Installing CLI tools: ${BREW_PACKAGES[*]}"
  brew install "${BREW_PACKAGES[@]}"
}

install_kitty() {
  [ "$WITH_KITTY" -eq 1 ] || return 0
  if [ "$OS" = Darwin ]; then
    if [ -d /Applications/kitty.app ] || brew list --cask kitty >/dev/null 2>&1; then
      say "kitty already installed"
    else
      say "Installing kitty"
      brew install --cask kitty
    fi
  else
    if [ -x "$HOME/.local/kitty.app/bin/kitty" ]; then
      say "kitty already installed"
    else
      say "Installing kitty (official installer, into ~/.local/kitty.app)"
      curl -fsSL https://sw.kovidgoyal.net/kitty/installer.sh | sh /dev/stdin launch=n
    fi
    mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"
    ln -sf "$HOME/.local/kitty.app/bin/kitty"  "$HOME/.local/bin/kitty"
    ln -sf "$HOME/.local/kitty.app/bin/kitten" "$HOME/.local/bin/kitten"
    # Desktop entry so it shows up in the app launcher
    for f in kitty.desktop kitty-open.desktop; do
      src="$HOME/.local/kitty.app/share/applications/$f"
      [ -f "$src" ] || continue
      sed -e "s|Icon=kitty|Icon=$HOME/.local/kitty.app/share/icons/hicolor/256x256/apps/kitty.png|g" \
          -e "s|Exec=kitty|Exec=$HOME/.local/kitty.app/bin/kitty|g" \
          "$src" > "$HOME/.local/share/applications/$f"
    done
  fi
}

# Official 1Password packages only. The signing key is checked against the
# fingerprint 1Password publishes before apt/dnf is allowed to trust it.
OP_KEY_URL="https://downloads.1password.com/linux/keys/1password.asc"
OP_KEY_FPR="3FEF9748469ADBE15DA7CA80AC2D62742012EA22"
OP_KEY_ID="AC2D62742012EA22"

op_fetch_key() { # op_fetch_key <file>: download the key, fail on fingerprint mismatch
  curl -fsSL "$OP_KEY_URL" -o "$1"
  local fpr
  fpr="$(gpg --show-keys --with-colons "$1" 2>/dev/null | awk -F: '/^fpr/ {print $10; exit}')"
  if [ "$fpr" != "$OP_KEY_FPR" ]; then
    echo "1Password signing key fingerprint mismatch (got '$fpr'); not installing." >&2
    return 1
  fi
}

op_verify_sig() { # op_verify_sig <file> <sig> <key>: check a detached signature against the verified key
  local home; home="$(mktemp -d)"
  gpg --homedir "$home" --batch --quiet --import "$3" 2>/dev/null
  if gpg --homedir "$home" --batch --status-fd 1 --verify "$2" "$1" 2>/dev/null \
       | grep -q "^\[GNUPG:\] VALIDSIG $OP_KEY_FPR "; then
    rm -rf "$home"; return 0
  fi
  rm -rf "$home"
  echo "1Password download signature check failed; not installing." >&2
  return 1
}

# ARM Linux: 1Password only ships the desktop app as a signed tarball (the
# arm64 apt repo carries just the CLI). Installed the way their docs describe.
op_install_tarball() {
  local tmp="$1" url="https://downloads.1password.com/linux/tar/stable/aarch64/1password-latest.tar.gz"
  say "Installing 1Password (official signed tarball, aarch64)"
  curl -fsSL "$url" -o "$tmp/1password.tar.gz"
  curl -fsSL "$url.sig" -o "$tmp/1password.tar.gz.sig"
  op_verify_sig "$tmp/1password.tar.gz" "$tmp/1password.tar.gz.sig" "$tmp/1password.asc" || return 1
  tar -xzf "$tmp/1password.tar.gz" -C "$tmp"
  $SUDO mkdir -p /opt/1Password
  $SUDO cp -R "$tmp"/1password-*/. /opt/1Password/
  # root-owned so nothing running as the user can swap the binaries
  # (chrome-sandbox must be a root setuid helper); before after-install.sh, which sets groups
  $SUDO chown -R root:root /opt/1Password
  $SUDO /opt/1Password/after-install.sh # polkit policy, sandbox perms, menu entry, /usr/bin/1password
}

install_1password() {
  [ "$WITH_1PASSWORD" -eq 1 ] || return 0
  if [ "$OS" = Darwin ]; then
    if [ -d /Applications/1Password.app ]; then say "1Password already installed"; return 0; fi
    say "Installing 1Password"
    brew install --cask 1password
    return 0
  fi
  if [ -x /opt/1Password/1password ]; then
    say "1Password already installed"; return 0
  fi
  have gpg || { warn "gpg is needed to verify 1Password's download; skipping 1Password"; return 0; }
  local tmp; tmp="$(mktemp -d)"
  op_fetch_key "$tmp/1password.asc" || return 1
  case "$(uname -m)" in
    aarch64|arm64)
      op_install_tarball "$tmp" ;;
    x86_64)
      if have apt-get; then
        say "Installing 1Password (official apt repo)"
        $SUDO gpg --batch --yes --dearmor --output /usr/share/keyrings/1password-archive-keyring.gpg "$tmp/1password.asc"
        echo "deb [arch=amd64 signed-by=/usr/share/keyrings/1password-archive-keyring.gpg] https://downloads.1password.com/linux/debian/amd64 stable main" \
          | $SUDO tee /etc/apt/sources.list.d/1password.list >/dev/null
        # debsig policy: lets debsig-verify check the .deb's own signature too
        $SUDO mkdir -p "/etc/debsig/policies/$OP_KEY_ID" "/usr/share/debsig/keyrings/$OP_KEY_ID"
        curl -fsSL https://downloads.1password.com/linux/debian/debsig/1password.pol \
          | $SUDO tee "/etc/debsig/policies/$OP_KEY_ID/1password.pol" >/dev/null
        $SUDO gpg --batch --yes --dearmor --output "/usr/share/debsig/keyrings/$OP_KEY_ID/debsig.gpg" "$tmp/1password.asc"
        $SUDO apt-get update -y
        $SUDO apt-get install -y 1password
      elif have dnf; then
        say "Installing 1Password (official rpm repo)"
        $SUDO rpm --import "$tmp/1password.asc"
        # same repo file 1Password's own package writes (packages are still signature-checked)
        printf '[1password]\nname=1Password Stable Channel\nbaseurl=https://downloads.1password.com/linux/rpm/stable/$basearch\nenabled=1\ngpgcheck=1\ngpgkey=%s\n' "$OP_KEY_URL" \
          | $SUDO tee /etc/yum.repos.d/1password.repo >/dev/null
        $SUDO dnf install -y 1password
      else
        warn "No official 1Password repo for this distro; install it from https://1password.com/downloads/linux"
      fi ;;
    *)
      warn "1Password has no build for $(uname -m); skipping" ;;
  esac
  rm -rf "$tmp"
}

# ---------------------------------------------------------------- config links
link() { # link <repo path> <target>
  local src="$REPO/$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    return 0
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    mkdir -p "$BACKUP"
    mv "$dst" "$BACKUP/"
    BACKED_UP=1
    warn "backed up existing $dst -> $BACKUP/"
  fi
  ln -s "$src" "$dst"
  say "linked $dst"
}

link_configs() {
  link zsh/.zshrc            "$HOME/.zshrc"
  link git/.gitconfig        "$HOME/.gitconfig"
  link kitty/kitty.conf      "$HOME/.config/kitty/kitty.conf"
  link nvim                  "$HOME/.config/nvim"
  git_local_config
}

# Commit signing goes through 1Password's SSH agent; its path differs per OS.
git_local_config() {
  local f="$HOME/.gitconfig.local"
  # keep a hand-edited file; regenerate the "signing disabled" placeholder
  [ -f "$f" ] && ! grep -q '^# 1Password not found at install time' "$f" && return 0
  local signer=""
  for p in /Applications/1Password.app/Contents/MacOS/op-ssh-sign /opt/1Password/op-ssh-sign; do
    [ -x "$p" ] && signer="$p" && break
  done
  if [ -n "$signer" ]; then
    printf '[gpg "ssh"]\n\tprogram = %s\n' "$signer" > "$f"
    say "git signing via 1Password ($signer)"
  else
    printf '# 1Password not found at install time; signing disabled.\n# Install 1Password, delete this file and re-run install.sh to enable it.\n[commit]\n\tgpgsign = false\n' > "$f"
    warn "1Password's op-ssh-sign not found: commit signing disabled in ~/.gitconfig.local"
  fi
}

# ---------------------------------------------------------------- finishing
set_default_shell() {
  local zsh_path
  zsh_path="$(command -v zsh)"
  # chsh only accepts shells listed in /etc/shells; prefer the system zsh
  for p in /bin/zsh /usr/bin/zsh; do [ -x "$p" ] && zsh_path="$p" && break; done
  case "$(basename "${SHELL:-}")" in zsh) return 0 ;; esac
  grep -qx "$zsh_path" /etc/shells || echo "$zsh_path" | $SUDO tee -a /etc/shells >/dev/null
  say "Changing default shell to $zsh_path (may ask for your password)"
  if [ "$OS" = Linux ]; then
    $SUDO chsh -s "$zsh_path" "$(id -un)" || warn "chsh failed; run: chsh -s $zsh_path"
  else
    chsh -s "$zsh_path" || warn "chsh failed; run: chsh -s $zsh_path"
  fi
}

bootstrap_nvim() {
  say "Installing neovim plugins (pinned by lazy-lock.json), parsers and LSP tools"
  local log="$HOME/.cache/terminal-conf-nvim-bootstrap.log"
  mkdir -p "$(dirname "$log")"
  # nvim-bootstrap.lua waits for the background treesitter/Mason installs;
  # quitting straight after the restore would abort them.
  if nvim --headless "+Lazy! restore" "+luafile $REPO/nvim-bootstrap.lua" >"$log" 2>&1; then
    say "nvim plugins, parsers and LSP tools installed"
  else
    warn "plugin install had errors (see $log); open nvim and run :Lazy"
  fi
}

main() {
  if [ "$LINKS_ONLY" -eq 0 ]; then
    case "$OS" in
      Darwin) ;;
      Linux)  linux_prereqs ;;
      *) echo "Unsupported OS: $OS" >&2; exit 1 ;;
    esac
    install_brew
    install_packages
    install_kitty
    install_1password
  fi
  link_configs
  if [ "$LINKS_ONLY" -eq 0 ]; then
    set_default_shell
    bootstrap_nvim
  fi
  say "Done. Open a new terminal (or run: exec zsh)."
  [ "$BACKED_UP" -eq 1 ] && say "Old files were moved to $BACKUP"
  return 0
}

main
