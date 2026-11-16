# shellcheck shell=sh
# Omarchy client: ed25519 key + SSH Host block for Tailscale WSL GPU host.
# Defaults match working setup: HostName ittisafur, User itti.
# Override with REMOTE_WSL_HOST / REMOTE_WSL_USER (e.g. from ~/.env).

_REMOTE_WSL_BEGIN="# BEGIN remote-wsl (dotfiles)"
_REMOTE_WSL_END="# END remote-wsl (dotfiles)"

_ensure_trailing_newline() {
  _f=$1
  [ -s "$_f" ] || return 0
  [ "$(tail -c1 "$_f" | wc -l)" -eq 0 ] || return 0
  printf '\n' >>"$_f"
}

_remote_wsl_block() {
  _host=${REMOTE_WSL_HOST:-ittisafur}
  _user=${REMOTE_WSL_USER:-itti}
  cat <<EOF
$_REMOTE_WSL_BEGIN
# Tailscale runs inside WSL — SSH straight into Linux there.
Host win wsl $_host
  HostName $_host
  User $_user
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
$_REMOTE_WSL_END
EOF
}

_remote_wsl_upsert_config() {
  _cfg="$HOME/.ssh/config"
  _tmp="${_cfg}.tmp.$$"
  _block=$(_remote_wsl_block)

  if [ -f "$_cfg" ] && grep -Fq "$_REMOTE_WSL_BEGIN" "$_cfg"; then
    # Replace existing marked block (awk between markers inclusive).
    awk -v begin="$_REMOTE_WSL_BEGIN" -v end="$_REMOTE_WSL_END" '
      $0 == begin { skip=1; next }
      $0 == end { skip=0; next }
      !skip { print }
    ' "$_cfg" >"$_tmp" || {
      rm -f "$_tmp"
      return 1
    }
    _ensure_trailing_newline "$_tmp"
    printf '%s\n' "$_block" >>"$_tmp"
    mv "$_tmp" "$_cfg"
    log "updated: ~/.ssh/config remote-wsl block (Host=${REMOTE_WSL_HOST:-ittisafur} User=${REMOTE_WSL_USER:-itti})"
  elif [ -f "$_cfg" ]; then
    _ensure_trailing_newline "$_cfg"
    printf '\n%s\n' "$_block" >>"$_cfg"
    log "appended: ~/.ssh/config remote-wsl block"
  else
    printf '%s\n' "$_block" >"$_cfg"
    log "created: ~/.ssh/config remote-wsl block"
  fi

  chmod 600 "$_cfg" || warn "failed: chmod 600 ~/.ssh/config"
}

install_remote_wsl() {
  ensure_dir "$HOME/.ssh"
  chmod 700 "$HOME/.ssh" || warn "failed: chmod 700 ~/.ssh"

  if [ -f "$HOME/.ssh/id_ed25519" ] && [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
    log "present: ~/.ssh/id_ed25519"
  else
    need_cmd ssh-keygen
    log "ssh-keygen -t ed25519 (empty passphrase)"
    ssh-keygen -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519" || {
      warn "failed: ssh-keygen"
      return 0
    }
  fi

  _remote_wsl_upsert_config || warn "failed: upsert ~/.ssh/config"

  if [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
    log "pubkey: $HOME/.ssh/id_ed25519.pub"
    log "WSL authorized_keys (run on WSL):"
    log "  REMOTE_SSH_PUBKEY='$(cat "$HOME/.ssh/id_ed25519.pub")' ./install/wsl/bootstrap.sh"
    log "verify from Omarchy: ssh wsl 'whoami; nvidia-smi -L'"
    log "next (after WSL bootstrap): ./install/wsl/push-dotfiles.sh"
    log "clipboard on Omarchy: wslp  or  SUPER+ALT+V"
  fi
}
