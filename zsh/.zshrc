# Managed by terminal-conf (symlinked). Machine-specific stuff goes in ~/.zshrc.local

# --- Homebrew (macOS Apple Silicon / Intel, or Linuxbrew) ---
for _brew in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew"; do
  if [[ -x $_brew ]]; then eval "$($_brew shellenv zsh)"; break; fi
done
unset _brew

export PATH="$HOME/.local/bin:$HOME/.local/kitty.app/bin:$PATH"
export EDITOR=nvim VISUAL=nvim

# --- SSH keys from 1Password's agent (Settings > Developer > Use the SSH agent) ---
for _sock in "$HOME/.1password/agent.sock" \
             "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"; do
  if [[ -S $_sock ]]; then export SSH_AUTH_SOCK=$_sock; break; fi
done
unset _sock

# --- Prompt ---
export PROMPT='%F{046}%n@%m%f:%F{033}%~%f$ '

# --- History ---
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt share_history hist_ignore_dups hist_ignore_space

# --- Completion ---
autoload -Uz compinit && compinit

# --- Tools ---
command -v fzf    >/dev/null && source <(fzf --zsh)
command -v zoxide >/dev/null && eval "$(zoxide init zsh --cmd cd)"

# --- Aliases ---
alias ls='eza -lh --group-directories-first --icons=never --sort date'
alias lsa='ls -a'
alias lt='eza --tree --level=2 --long --icons --git'
alias lta='lt -a'
alias grep='grep --color=auto'
alias gs='git status'
alias vim='nvim'
# kitty's ssh kitten copies terminfo to the remote; only use it inside kitty
[[ $TERM == xterm-kitty ]] && alias ssh='kitty +kitten ssh'

# --- Per-machine overrides (not tracked) ---
[[ -f ~/.zshrc.local ]] && source ~/.zshrc.local
