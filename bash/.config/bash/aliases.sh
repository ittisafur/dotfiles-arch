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
if command -v cursor-agent >/dev/null 2>&1; then
  alias a='cursor-agent'
elif command -v agent >/dev/null 2>&1; then
  alias a='agent'
fi

alias bashrc='${EDITOR:-nvim} "$HOME/.config/bash/rc"'
alias ghosttyrc='${EDITOR:-nvim} ~/.config/ghostty/config'

# --- Project shortcuts (local Works tree) ---
alias DFS='cd "$HOME/dotfiles"'
alias KWorks='cd "$HOME/Works"'
alias NextGen='cd "$HOME/Works/NextGen"'
alias Works='cd "$HOME/Works"'
alias HRH='cd "$HOME/Works/HRH"'
alias Kanarys='cd "$HOME/Works/Kanarys"'
alias AI_Test='cd "$HOME/Works/AI_Test"'
alias Transcend='cd /run/media/undefined/Transcend'
alias ittisafurcom='cd "$HOME/Works/website"'

# Home Reading Helper (actual clone paths on this machine)
alias HRHBE='cd "$HOME/Works/HRH/home-reading-helper-backend"'
alias HRHFE='cd "$HOME/Works/HRH/home-reading-helper-frontend"'
alias HRHBERW='cd "$HOME/Works/NextGen/home-reading-helper/railway/home-reading-helper-backend"'
alias HRHFERW='cd "$HOME/Works/NextGen/home-reading-helper/railway/home-reading-helper-frontend"'

# Real dir is LevantarLabs; keep LevanterLabs as a spelling alias
alias LevantarLabs='cd "$HOME/Works/LevantarLabs"'
alias LevanterLabs='cd "$HOME/Works/LevantarLabs"'
alias PersonalWebsite='cd "$HOME/Works/LevantarLabs/website/version_two/website"'
alias Learning='cd "$HOME/Works/LevantarLabs/Learning"'
alias Forgenship='cd "$HOME/Works/ForgenShip"'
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
alias Raush='cd "/run/media/undefined/Works/Clients/Raush/"'
alias Protoconn='cd "/run/media/undefined/Works/Clients/Protoconn/webapp/"'
alias Chriss='cd "/run/media/undefined/Works/Clients/chriss/banana-club/"'
alias Lasogette='cd "/run/media/undefined/Works/Clients/Bloopy/dama/lasogette/"'
alias Neudevinc='cd "/run/media/undefined/Works/Clients/Neudevinc/"'
alias Recast='cd "/run/media/undefined/Works/Clients/Recast/Recast/"'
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

# gcloud configs (scripts from stowed gcp-scripts → ~/.local/bin/gcp)
alias gcloud-hrh-support='source ~/.local/bin/gcp/gcloud-hrh-support.sh'
alias gcloud-hrh='source ~/.local/bin/gcp/gcloud-hrh.sh'
alias gcloud-rnd='source ~/.local/bin/gcp/gcloud-rnd.sh'
alias gcloud-personal='source ~/.local/bin/gcp/gcloud-personal.sh'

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
if command -v xdg-open >/dev/null 2>&1; then
  alias claude-mem-ui='xdg-open http://127.0.0.1:37700'
fi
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
