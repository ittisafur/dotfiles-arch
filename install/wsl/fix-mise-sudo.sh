#!/bin/bash
# Run on WSL with a TTY so sudo can prompt once.
# Usage: ssh -tt wsl 'bash ~/dotfiles/install/wsl/fix-mise-sudo.sh'
set -euo pipefail
export PATH="${HOME}/.local/bin:${PATH}"

log() { printf '%s\n' "$*"; }

log "==> sudo batch — enter WSL password if prompted"
sudo -v
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq stow
sudo chsh -s /usr/bin/bash itti
log "login shell: $(getent passwd itti | cut -d: -f7)"
stow --version | head -1

log "==> mise self-update"
mise self-update -y 2>/dev/null || mise self-update || true
log "mise: $(mise --version)"

log "==> remove broken freethreaded python@3.13.18"
rm -rf "${HOME}/.local/share/mise/installs/python/3.13.18" || true
mise uninstall -y python@3.13.18 2>/dev/null || true

log "==> mise install node + python (non-freethreaded)"
MISE_PYTHON_PRECOMPILED_FLAVOR=install_only_stripped mise install node python

log "==> mise install vercel (needs node)"
eval "$(mise activate bash)"
mise install vercel || log "warn: vercel install failed (non-fatal)"
mise reshim || true

log "==> versions"
node -v || true
python -V || true
command -v vercel && vercel --version || true
mise ls | head -50

log "DONE_SUDO_BATCH"
