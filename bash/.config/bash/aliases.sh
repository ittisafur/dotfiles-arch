# Personal aliases (bash) — restored from prior Zap/zsh setup

alias ls='ls --color=auto'
alias ll='ls -lah --color=auto'
alias la='ls -A --color=auto'
alias l='ls -CF --color=auto'
alias grep='grep --color=auto'
alias diff='diff --color=auto'

# Ubuntu ships fd as fdfind
if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
  alias fd=fdfind
fi

# Arch / Omarchy-only package helpers
if command -v pacman >/dev/null 2>&1; then
  alias pac='sudo pacman'
  alias pacs='sudo pacman -S'
  alias pacr='sudo pacman -Rns'
  alias pacu='sudo pacman -Syu'
  alias pacq='pacman -Qs'
fi
if command -v yay >/dev/null 2>&1; then
  alias yays='yay -S'
  alias yayu='yay -Syu'
fi

alias v='nvim'
alias vim='nvim'
n() { if [ "$#" -eq 0 ]; then command nvim .; else command nvim "$@"; fi; }

# tmux + agent layouts (functions live in tmux-dev.sh)
# wslp — Omarchy clipboard image → WSL tmux path (~/.local/bin/wslp)
alias t='tmux attach || tmux new -s Work'
alias ic='tdl c'
alias ix='tdl cx'
alias icx='tdl c cx'

# Soft agent aliases — only when the CLI exists (WSL-safe)
if command -v opencode >/dev/null 2>&1; then
  alias c='opencode --auto'
fi
if command -v claude >/dev/null 2>&1; then
  alias cx='printf "\033[2J\033[3J\033[H" && claude --permission-mode auto'
fi
if command -v codex >/dev/null 2>&1; then
  alias cy='codex --approve-for-me'
fi
if command -v agent-wayland >/dev/null 2>&1; then
  alias a='agent-wayland'
elif command -v cursor-agent >/dev/null 2>&1; then
  alias a='cursor-agent'
elif command -v agent >/dev/null 2>&1; then
  alias a='agent'
fi

alias bashrc='${EDITOR:-nvim} "$HOME/.config/bash/rc"'
alias ghosttyrc='${EDITOR:-nvim} ~/.config/ghostty/config'

# --- Project shortcuts (local Works tree) ---
# Client project shortcuts live in the private overlay's aliases.sh (sourced by rc after this file).
alias DFS='cd "$HOME/dotfiles"'
alias KWorks='cd "$HOME/Works"'
alias Works='cd "$HOME/Works"'
alias AI_Test='cd "$HOME/Works/AI_Test"'
alias Transcend='cd /run/media/undefined/Transcend'
alias ittisafurcom='cd "$HOME/Works/website"'

# Real dir is LevantarLabs; keep LevanterLabs as a spelling alias
alias LevantarLabs='cd "$HOME/Works/LevantarLabs"'
alias LevanterLabs='cd "$HOME/Works/LevantarLabs"'
alias PersonalWebsite='cd "$HOME/Works/LevantarLabs/website/version_two/website"'
alias Learning='cd "$HOME/Works/LevantarLabs/Learning"'
alias writeups='cd "$HOME/writeups/my-writeups"'
alias aws-terra='cd "$HOME/Works/Terraform/aws-terra"'

# External drive shortcuts (no-op if drive unmounted — cd will error clearly)
alias Nexify='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React/practice/nexify/"'
alias Techdiary='cd "/run/media/undefined/Works/Codes and Projects/Open Source/kingRayhan/Tech Diary/"'
alias Node='cd "/run/media/undefined/Works/Codes and Projects/Node"'
alias Nest='cd "/run/media/undefined/Works/Codes and Projects/Javascript/Nest"'
alias Pwebsite='cd "/run/media/undefined/Works/Codes and Projects/Personal/ittisafur.com/"'
alias Jpegdegens='cd "/run/media/undefined/Works/Codes and Projects/Blockchain/FEM - Blockchain/jpegdegens/"'
alias TypeScript='cd "/run/media/undefined/Works/Codes and Projects/TypeScript/"'
alias Movieapp='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React/projects/movie-indexer"'
alias Redux='cd "/run/media/undefined/Works/Codes and Projects/Redux/"'
alias Rust='cd "/run/media/undefined/Works/Codes and Projects/Rust/"'
alias Flutter='cd "/run/media/undefined/Works/Codes and Projects/Flutter/"'
alias Laravel='cd "/run/media/undefined/Works/Codes and Projects/Laravel"'
alias Shopify='cd "/run/media/undefined/Works/Codes and Projects/Shopify/"'
alias Wordpress='cd "/run/media/undefined/Works/Codes and Projects/Wordpress"'
alias NodeJonas='cd "/run/media/undefined/Works/Codes and Projects/Javascript/Node/jonas"'
alias React='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React"'
alias Next='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React/Next"'
alias Templates='cd "/run/media/undefined/Works/Templates"'
alias Golang='cd "/run/media/undefined/Works/Codes and Projects/Golang"'
alias Python='cd "/run/media/undefined/Works/Codes and Projects/Python"'
alias SaaS='cd "/run/media/undefined/Works/Codes and Projects/Personal/SaaS"'
alias ReactTrade='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React/projects/react-trade"'
alias SupaShip='cd "/run/media/undefined/Works/Codes and Projects/Javascript/React/projects/supaship"'

alias Ytp='pipe-viewer -n --no-video --player=mpvt'

# gcloud configs (stowed gcp-scripts -> ~/.local/bin/gcp): `gcloud-use NAME`, plus one alias gcloud-<NAME> per row of
# install/gcloud-accounts.tsv and of the private overlay's gcloud-accounts.tsv (a NAME starting with gcloud- keeps it once).
alias gcloud-use='source ~/.local/bin/gcp/gcloud-use.sh'
while IFS=$'\t' read -r _gc_name _gc_rest; do
  case "$_gc_name" in ''|'#'*|*[!A-Za-z0-9_-]*) continue ;; esac
  # shellcheck disable=SC2139  # expanded now on purpose: one alias per configuration
  alias "gcloud-${_gc_name#gcloud-}=source ~/.local/bin/gcp/gcloud-use.sh $_gc_name"
done < <(cat "${DOTFILES_DIR:-$HOME/dotfiles}/install/gcloud-accounts.tsv" \
             "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/gcloud-accounts.tsv" 2>/dev/null)
unset _gc_name _gc_rest

# Weather / IM (Omarchy helpers — skip when missing)
if command -v weather-unit-toggle >/dev/null 2>&1; then
  alias weather-f='weather-unit-toggle imperial'
  alias weather-c='weather-unit-toggle metric'
fi
if command -v im-toggle >/dev/null 2>&1; then
  alias bn='im-toggle bn'
  alias en='im-toggle en'
fi

# Agents / DBs / k8s
if command -v hermes-desktop >/dev/null 2>&1; then
  alias hermes-ui='hermes-desktop'
fi
if command -v hermes >/dev/null 2>&1; then
  alias hermes-doc='hermes doctor'
fi
if command -v minikube >/dev/null 2>&1; then
  alias mk='minikube'
fi
alias pg='PGPASSWORD="${POSTGRES_PASSWORD:-password}" psql -h 127.0.0.1 -U "${POSTGRES_USER:-undefined}" -d "${POSTGRES_DB:-postgres}"'
# ~/.local/bin/mysql wrapper forces TCP; these are conveniences only
alias mysql97='mysql -u "${MYSQL_USER:-undefined}" -p"${MYSQL_PASSWORD:-password}" "${MYSQL_DATABASE:-undefined}"'
alias mysql8='mysql97' # backwards-compat name
