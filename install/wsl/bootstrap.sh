#!/bin/sh
# WSL (Ubuntu) host bootstrap for Tailscale SSH + GPU access from Omarchy.
# Primary path: Tailscale INSIDE WSL → ssh from Omarchy to MagicDNS name.
#
# Usage (from WSL, after cloning dotfiles):
#   REMOTE_SSH_PUBKEY='ssh-ed25519 AAAA… comment' ./install/wsl/bootstrap.sh
#   ./install/wsl/bootstrap.sh /path/to/id_ed25519.pub
#   # or place id_ed25519.pub next to this script
#
# Optional: TAILSCALE_AUTHKEY=tskey-… for non-interactive Tailscale login.

set -eu

SCRIPT_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    printf 'error: missing required command: %s\n' "$1" >&2
    exit 1
  }
}

_resolve_pubkey() {
  if [ -n "${REMOTE_SSH_PUBKEY:-}" ]; then
    printf '%s\n' "$REMOTE_SSH_PUBKEY"
    return 0
  fi
  if [ -n "${1:-}" ] && [ -f "$1" ]; then
    cat "$1"
    return 0
  fi
  if [ -f "$SCRIPT_DIR/id_ed25519.pub" ]; then
    cat "$SCRIPT_DIR/id_ed25519.pub"
    return 0
  fi
  return 1
}

_pubkey_already_present() {
  _key=$1
  _auth=$2
  [ -f "$_auth" ] || return 1
  # Compare on key type + key material (fields 1–2), ignore comment drift.
  _mat=$(printf '%s' "$_key" | awk '{print $1" "$2}')
  [ -n "$_mat" ] || return 1
  awk -v m="$_mat" '$1" "$2 == m { found=1 } END { exit !found }' "$_auth"
}

_sshd_active() {
  systemctl is-active --quiet ssh 2>/dev/null ||
    systemctl is-active --quiet sshd 2>/dev/null
}

_port_22_listening() {
  ss -ltn 2>/dev/null | grep -q ':22 ' ||
    netstat -ltn 2>/dev/null | grep -q ':22 '
}

_ensure_sshd() {
  if command -v sshd >/dev/null 2>&1 || dpkg -s openssh-server >/dev/null 2>&1; then
    log "present: openssh-server"
  else
    need_cmd sudo
    log "apt: install openssh-server"
    sudo apt-get update -qq
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq openssh-server
  fi

  if command -v systemctl >/dev/null 2>&1; then
    if _sshd_active; then
      log "present: sshd active"
    else
      log "enable --now ssh"
      sudo systemctl enable --now ssh 2>/dev/null ||
        sudo systemctl enable --now sshd 2>/dev/null ||
        warn "failed: enable ssh/sshd (start manually)"
    fi
    return 0
  fi

  # WSL without systemd — start sshd if not listening
  if _port_22_listening; then
    log "present: port 22 listening"
  else
    log "service ssh start"
    sudo service ssh start 2>/dev/null || sudo service sshd start 2>/dev/null ||
      warn "failed: start ssh — run: sudo service ssh start"
  fi
}

_ensure_authorized_key() {
  _pub=$1
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  _auth="$HOME/.ssh/authorized_keys"
  touch "$_auth"
  chmod 600 "$_auth"

  if _pubkey_already_present "$_pub" "$_auth"; then
    log "present: authorized_keys already has this pubkey"
  else
    printf '%s\n' "$_pub" >>"$_auth"
    log "appended pubkey to ~/.ssh/authorized_keys"
  fi
}

_tailscale_logged_in() {
  command -v tailscale >/dev/null 2>&1 || return 1
  _state=$(tailscale status --json 2>/dev/null | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)
  [ "$_state" = "Running" ] || [ "$_state" = "Starting" ]
}

_ensure_tailscale() {
  if ! command -v tailscale >/dev/null 2>&1; then
    warn "tailscale not installed"
    warn "  curl -fsSL https://tailscale.com/install.sh | sh"
    warn "  then: sudo tailscale up"
    return 0
  fi
  log "present: tailscale binary"

  if _tailscale_logged_in; then
    log "present: tailscale logged in"
    tailscale status 2>/dev/null | head -n 5 || true
  elif [ -n "${TAILSCALE_AUTHKEY:-}" ]; then
    log "tailscale up --accept-routes (auth key)"
    sudo tailscale up --accept-routes --auth-key="$TAILSCALE_AUTHKEY" ||
      warn "failed: tailscale up with auth key"
  else
    warn "tailscale logged out — run: sudo tailscale up"
    warn "  (same account as Omarchy; optional TAILSCALE_AUTHKEY=…)"
  fi
}

_check_gpu() {
  if command -v nvidia-smi >/dev/null 2>&1; then
    log "gpu:"
    nvidia-smi -L 2>/dev/null || nvidia-smi 2>/dev/null | head -n 8 || true
  else
    warn "nvidia-smi missing — install/update NVIDIA Windows driver, then: wsl --update && wsl --shutdown"
    warn "  Do NOT install NVIDIA driver packages inside WSL"
  fi
}

main() {
  log "==> wsl bootstrap (user=$(id -un) host=$(hostname 2>/dev/null || echo unknown))"

  if ! _pub=$(_resolve_pubkey "${1:-}"); then
    warn "no pubkey — set REMOTE_SSH_PUBKEY, pass a .pub path, or place id_ed25519.pub in $SCRIPT_DIR"
    warn "  continuing with sshd + Tailscale + GPU checks only"
    _pub=""
  fi

  _ensure_sshd

  if [ -n "$_pub" ]; then
    _ensure_authorized_key "$_pub"
  fi

  _ensure_tailscale
  _check_gpu

  if [ "${SKIP_DEV_SHELL:-}" = 1 ]; then
    log "skip: dev-shell (SKIP_DEV_SHELL=1)"
  elif [ -x "$SCRIPT_DIR/dev-shell.sh" ] || [ -f "$SCRIPT_DIR/dev-shell.sh" ]; then
    log "==> invoking dev-shell"
    # shellcheck disable=SC1091
    sh "$SCRIPT_DIR/dev-shell.sh" || warn "dev-shell exited non-zero"
  else
    warn "missing $SCRIPT_DIR/dev-shell.sh"
  fi

  log "==> done"
  log "from Omarchy: ssh wsl 'whoami; nvidia-smi -L'"
  log "  (HostName defaults to ittisafur; User should match this WSL account: $(id -un))"
  log "dev shell: ssh wsl → t → tdl a"
}

main "$@"
