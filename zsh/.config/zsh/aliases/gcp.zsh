# GCP configuration aliases (legacy zsh layer; the bash layer generates the same set in aliases.sh).
# gcloud-use NAME switches to a configuration from install/gcloud-accounts.tsv or the private overlay's table.
alias gcloud-use="source ~/.local/bin/gcp/gcloud-use.sh"
alias gcloud-personal="gcloud-use personal"

# Client accounts and project shortcuts: the private overlay (not in git), when present.
[[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/aliases.sh" ]] && source "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/aliases.sh"
