# ============================================
# ZSH Configuration with Zap - Arch Linux
# ============================================

# Initialize Zap
[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/zap/zap.zsh" ] && \
    source "${XDG_DATA_HOME:-$HOME/.local/share}/zap/zap.zsh"

# ============================================
# PLUGINS
# ============================================

# Essential
plug "zsh-users/zsh-autosuggestions"
plug "zsh-users/zsh-syntax-highlighting"
plug "zsh-users/zsh-completions"
plug "zap-zsh/supercharge"

# Quality of life
plug "hlissner/zsh-autopair"              # Auto-close brackets
plug "agkozak/zsh-z"                       # Smart cd (like autojump)


# FZF integration (install fzf first: sudo pacman -S fzf)
plug "zap-zsh/fzf"

# Install mise plugin (activates mise + adds completions)
plug "wintermi/zsh-mise"

# ============================================
# PROMPT (Choose one)
# ============================================

# Option 1: Spaceship (feature-rich)
plug "spaceship-prompt/spaceship-prompt"

# Option 2: Starship (cross-shell, fast)
# Install: sudo pacman -S starship
# Then uncomment:
# eval "$(starship init zsh)"

# Option 3: Powerlevel10k
# plug "romkatv/powerlevel10k"

# Option 4: Pure (minimalist)
# plug "sindresorhus/pure"

# ============================================
# PATHS (Add your own)
# ============================================
export PATH="$HOME/.local/bin:$PATH"

# Android Studio Settings
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/tools:$ANDROID_HOME/tools/bin:$PATH"

# Go
# export GOPATH="$HOME/go"
# export PATH="$GOPATH/bin:$PATH"

# Rust
# export PATH="$HOME/.cargo/bin:$PATH"

# Node (using nvm)
# export NVM_DIR="$HOME/.nvm"
# [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

# ============================================
# DOTFILES
# ============================================
export DOTFILES_ZSH="$HOME/dotfiles/zsh"
export ZSH_CONFIG="$DOTFILES_ZSH/.config/zsh"

# ============================================
# COMPLETION
# ============================================
autoload -Uz compinit
compinit

# Load Functions 
plug "$ZSH_CONFIG/functions/main.zsh"

# Load Aliases
plug "$ZSH_CONFIG/aliases/main.zsh"

zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"

# ============================================
# HISTORY
# ============================================
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000

setopt appendhistory
setopt sharehistory
setopt hist_ignore_dups
setopt hist_ignore_all_dups
setopt hist_ignore_space
setopt hist_reduce_blanks
setopt inc_append_history

# ============================================
# OPTIONS
# ============================================
setopt auto_cd
setopt auto_pushd
setopt correct
setopt interactive_comments
setopt no_beep

# ============================================
# KEY BINDINGS
# ============================================
# bindkey -v                                  # Vim mode
# export KEYTIMEOUT=1

# History search with arrows
bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward

# ============================================
# ALIASES
# ============================================
alias ls='ls --color=auto'
alias ll='ls -lah --color=auto'
alias la='ls -A --color=auto'
alias l='ls -CF --color=auto'

alias grep='grep --color=auto'
alias diff='diff --color=auto'

# Pacman shortcuts
alias pac='sudo pacman'
alias pacs='sudo pacman -S'
alias pacr='sudo pacman -Rns'
alias pacu='sudo pacman -Syu'
alias pacq='pacman -Qs'

# Yay/Paru shortcuts (if using AUR helper)
alias yays='yay -S'
alias yayu='yay -Syu'

# Editor
alias v='nvim'
alias vim='nvim'

# Config shortcuts
alias zshrc='${EDITOR:-nvim} "$DOTFILES_ZSH/.zshrc"'
alias ghosttyrc='${EDITOR:-nvim} ~/.config/ghostty/config'

# Zap commands
alias zap-update='zap update all'
alias zap-list='zap list'
alias zap-clean='zap clean'

# ============================================
# ENVIRONMENT
# ============================================
export EDITOR='nvim'
export VISUAL='nvim'

# Man pages with colors
export LESS_TERMCAP_mb=$'\e[1;32m'
export LESS_TERMCAP_md=$'\e[1;32m'
export LESS_TERMCAP_me=$'\e[0m'
export LESS_TERMCAP_se=$'\e[0m'
export LESS_TERMCAP_so=$'\e[01;33m'
export LESS_TERMCAP_ue=$'\e[0m'
export LESS_TERMCAP_us=$'\e[1;4;31m'

# FZF Nord theme (if fzf installed)
if command -v fzf &> /dev/null; then
    export FZF_DEFAULT_OPTS='
        --height 40%
        --layout=reverse
        --border
        --color=bg+:#3B4252,bg:#2E3440,spinner:#81A1C1,hl:#616E88
        --color=fg:#D8DEE9,header:#616E88,info:#81A1C1,pointer:#81A1C1
        --color=marker:#81A1C1,fg+:#D8DEE9,prompt:#81A1C1,hl+:#81A1C1
    '
fi

# ============================================
# CUSTOM FUNCTIONS
# ============================================

# Extract any archive
extract() {
    if [ -f "$1" ]; then
        case "$1" in
            *.tar.bz2)   tar xjf "$1"   ;;
            *.tar.gz)    tar xzf "$1"   ;;
            *.tar.xz)    tar xJf "$1"   ;;
            *.bz2)       bunzip2 "$1"   ;;
            *.gz)        gunzip "$1"    ;;
            *.tar)       tar xf "$1"    ;;
            *.tbz2)      tar xjf "$1"   ;;
            *.tgz)       tar xzf "$1"   ;;
            *.zip)       unzip "$1"     ;;
            *.7z)        7z x "$1"      ;;
            *)           echo "'$1' cannot be extracted" ;;
        esac
    else
        echo "'$1' is not a valid file"
    fi
}

# Create directory and cd into it
mkcd() {
    mkdir -p "$1" && cd "$1"
}

# opencode
export PATH=/home/undefined/.opencode/bin:$PATH

eval "$(mise activate zsh)"


alias claude-mem='bun "/home/undefined/.claude/plugins/cache/thedotmack/claude-mem/10.5.2/scripts/worker-service.cjs"'

export AWS_PROFILE=ittisafur-aws
export AWS_REGION=us-east-1

# GCP aliases are defined in ~/.config/zsh/aliases/gcp.zsh (via dotfiles)

# ============================================
# OMARCHY SHELL INTEGRATION
# ============================================
# Quattro package path. Do not point this at ~/.local/share/omarchy —
# that is only a symlink, and omarchy-update-dev treats any other value
# as a git checkout.
if [[ -f /etc/omarchy.conf ]]; then
  source /etc/omarchy.conf
  export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
else
  export OMARCHY_PATH=/usr/share/omarchy
fi
export SUDO_EDITOR="$EDITOR"
export BAT_THEME=ansi
source $OMARCHY_PATH/default/bash/aliases
for f in $OMARCHY_PATH/default/bash/fns/*; do source "$f"; done


# pnpm
export PNPM_HOME="/home/undefined/.local/share/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac
# pnpm end

# Resend CLI
export PATH="$HOME/.resend/bin:$PATH"
