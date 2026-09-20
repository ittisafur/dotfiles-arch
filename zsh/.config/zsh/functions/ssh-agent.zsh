# Ensure ssh-agent is running; unlock once per session with: ssh-unlock
if [[ -z "${SSH_AUTH_SOCK:-}" ]]; then
  eval "$(ssh-agent -s)" >/dev/null
fi

ssh-unlock() {
  ssh-add "$HOME/.ssh/id_ed25519"
}
