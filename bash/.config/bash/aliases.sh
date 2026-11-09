# Personal aliases (bash) — restored from prior Zap/zsh setup

alias ls='ls --color=auto'
alias ll='ls -lah --color=auto'
alias la='ls -A --color=auto'
alias l='ls -CF --color=auto'
alias grep='grep --color=auto'
alias diff='diff --color=auto'

alias pac='sudo pacman'
alias pacs='sudo pacman -S'
alias pacr='sudo pacman -Rns'
alias pacu='sudo pacman -Syu'
alias pacq='pacman -Qs'

alias yays='yay -S'
alias yayu='yay -Syu'

alias v='nvim'
alias vim='nvim'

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

# Weather / IM
alias weather-f='weather-unit-toggle imperial'
alias weather-c='weather-unit-toggle metric'
alias bn='im-toggle bn'
alias en='im-toggle en'

# Agents / DBs / k8s
alias claude-mem-ui='xdg-open http://127.0.0.1:37700'
alias hermes-ui='hermes-desktop'
alias hermes-doc='hermes doctor'
alias mk='minikube'
alias pg='PGPASSWORD="${POSTGRES_PASSWORD:-password}" psql -h 127.0.0.1 -U "${POSTGRES_USER:-undefined}" -d "${POSTGRES_DB:-postgres}"'
# ~/.local/bin/mysql wrapper forces TCP; these are conveniences only
alias mysql97='mysql -u "${MYSQL_USER:-undefined}" -p"${MYSQL_PASSWORD:-password}" "${MYSQL_DATABASE:-undefined}"'
alias mysql8='mysql97' # backwards-compat name
