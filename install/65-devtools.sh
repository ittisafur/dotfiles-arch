# shellcheck shell=sh
# Docker, OpenJDK, Rust, Go, lazygit, lazydocker, and foot as default terminal.

_pkg_present() {
  pacman -Q "$1" >/dev/null 2>&1
}

_repo_add() {
  _pkg=$1
  if _pkg_present "$_pkg"; then
    log "present: $_pkg"
    return 0
  fi
  need_cmd omarchy
  log "pkg: $_pkg"
  omarchy pkg add "$_pkg" || warn "failed: $_pkg"
}

_in_docker_group_configured() {
  # Prefer Omarchy helper when available.
  if command -v omarchy-sudo-docker >/dev/null 2>&1; then
    # --configured: exit 0 when sudoless NOT configured (inverted naming in helper)
    # Read getent instead for clarity.
    :
  fi
  getent group docker 2>/dev/null | grep -qE "(^|,)${USER:-$(id -un)}(,|$)"
}

install_devtools() {
  need_cmd omarchy

  # --- Terminal: foot only ---
  _repo_add foot
  if command -v omarchy-default-terminal >/dev/null 2>&1; then
    _cur=$(omarchy-default-terminal 2>/dev/null || true)
    if [ "$_cur" = "foot" ]; then
      log "default terminal already foot"
    else
      log "setting default terminal to foot"
      omarchy-default-terminal foot || warn "could not set default terminal"
    fi
  elif [ ! -f "$HOME/.config/xdg-terminals.list" ]; then
    ensure_dir "$HOME/.config"
    printf '%s\n' '# Terminal preference for xdg-terminal-exec' 'foot.desktop' >"$HOME/.config/xdg-terminals.list"
    log "wrote ~/.config/xdg-terminals.list (foot)"
  fi

  # --- Docker ---
  _repo_add docker
  _repo_add docker-compose
  _repo_add docker-buildx

  if systemctl is-enabled docker >/dev/null 2>&1; then
    log "docker.service enabled"
  else
    log "enabling docker.service"
    sudo systemctl enable --now docker 2>/dev/null || \
      pkexec systemctl enable --now docker 2>/dev/null || \
      warn "enable docker manually: sudo systemctl enable --now docker"
  fi

  if ! systemctl is-active docker >/dev/null 2>&1; then
    sudo systemctl start docker 2>/dev/null || \
      pkexec systemctl start docker 2>/dev/null || \
      warn "start docker manually: sudo systemctl start docker"
  fi

  if _in_docker_group_configured; then
    log "user already in docker group"
  else
    if [ -n "${FORCE:-}" ]; then
      log "FORCE=1: adding $USER to docker group (sudoless docker)"
      sudo usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || \
        pkexec usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || \
        warn "could not add user to docker group"
      if command -v omarchy-state >/dev/null 2>&1; then
        omarchy-state set reboot-required 2>/dev/null || true
      fi
      warn "docker group applies after reboot (or new login session)"
    else
      warn "not in docker group — run with FORCE=1 or: omarchy setup security sudoless docker"
      warn "until then: sudo docker … / omarchy-launch-docker-tui"
    fi
  fi

  # --- lazygit / lazydocker ---
  _repo_add lazygit
  _repo_add lazydocker

  # --- Network + local k8s ---
  _repo_add wget
  _repo_add minikube
  if command -v kubectl >/dev/null 2>&1; then
    log "kubectl present: $(command -v kubectl)"
  elif command -v mise >/dev/null 2>&1; then
    mise use --global kubectl@latest 2>/dev/null || warn "mise kubectl failed"
  else
    warn "kubectl missing — install via mise or pacman"
  fi
  if command -v gke-gcloud-auth-plugin >/dev/null 2>&1; then
    log "gke-gcloud-auth-plugin present (GKE auth)"
  else
    warn "gke-gcloud-auth-plugin missing — install google-cloud-cli (apps module)"
  fi

  # --- Languages: prefer Omarchy/mise where possible; OpenJDK via pacman too ---
  _repo_add jdk-openjdk

  if command -v mise >/dev/null 2>&1; then
    log "mise: ensure go + java (+ rust if listed)"
    # Pin into global mise config without interactive prompts
    mise use --global go@latest 2>/dev/null || warn "mise go failed"
    mise use --global java@latest 2>/dev/null || warn "mise java failed (jdk-openjdk still installed)"
    # rust is both pacman + mise in this setup; keep mise rust if configured
    if grep -qE '^rust\s*=' "$HOME/.config/mise/config.toml" 2>/dev/null || \
      grep -qE '^rust\s*=' "$DOTFILES_ROOT/mise/.config/mise/config.toml" 2>/dev/null; then
      mise use --global rust@latest 2>/dev/null || warn "mise rust failed"
    fi
    mise install 2>/dev/null || warn "mise install had errors"
  else
    warn "mise missing — installing go/rust via pacman"
    _repo_add go
    _repo_add rust
  fi

  # System rust as backup if mise rust missing
  if ! command -v rustc >/dev/null 2>&1; then
    _repo_add rust
  fi
  if ! command -v go >/dev/null 2>&1; then
    _repo_add go
  fi

  log "devtools ready: docker java rust go lazygit lazydocker foot wget minikube"
  log "k8s play: minikube start --driver=docker ; GKE: gcloud-hrh && kubectl get pods -A"
}
