# Personal aliases (bash)

alias ls='ls --color=auto'
alias ll='ls -lah --color=auto'
alias la='ls -A --color=auto'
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

alias DFS='cd "$HOME/dotfiles"'
alias KWorks='cd "$HOME/Works"'
alias NextGen='cd "$HOME/Works/NextGen"'

# Weather unit toggle helper
alias weather-f='weather-unit-toggle imperial'
alias weather-c='weather-unit-toggle metric'

# Input method
alias bn='im-toggle bn'
alias en='im-toggle en'

# Claude-Mem worker UI
alias claude-mem-ui='xdg-open http://127.0.0.1:37700'

# Local Postgres
alias pg='psql -h 127.0.0.1 -U postgres'

alias hermes-ui='hermes-desktop'
alias hermes-doc='hermes doctor'
