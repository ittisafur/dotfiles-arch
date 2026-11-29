# shellcheck shell=sh
# Docker, OpenJDK, Rust, Go, lazygit, lazydocker, and foot as default terminal.

_in_docker_group_configured() {
  # Prefer Omarchy helper when available.
  if command -v omarchy-sudo-docker >/dev/null 2>&1; then
    # --configured: exit 0 when sudoless NOT configured (inverted naming in helper)
    # Read getent instead for clarity.
    :
  fi
  getent group docker 2>/dev/null | grep -qE "(^|,)${USER:-$(id -un)}(,|$)"
}

# Repo packages the host has: git-lfs, clang/llvm toolchain, just, speedtest-cli.
DEVTOOLS_EXTRA_PKGS="git-lfs clang llvm just speedtest-cli"
# `uv tool install` names (CLIs installed into ~/.local/bin).
DEVTOOLS_UV_TOOLS="browser-use git-filter-repo"

_devtools_pkgs() {
  for _dp in $DEVTOOLS_EXTRA_PKGS; do
    _repo_add "$_dp"
  done
}

# gke-gcloud-auth-plugin (GKE kubectl auth) is no longer packaged on the AUR, so nothing is installed blindly. It is a
# single static binary; the Arch gcloud packages disable `gcloud components install` (config.json disable_updater=true,
# checked on the full package), so the route that works is copying it. One warn, never a failure.
_devtools_gke_plugin() {
  if command -v gke-gcloud-auth-plugin >/dev/null 2>&1; then
    log "gke-gcloud-auth-plugin present (GKE auth)"
    return 0
  fi
  warn "gke-gcloud-auth-plugin missing: no longer packaged on the AUR and 'gcloud components install' is disabled in the Arch gcloud packages; copy the static binary /opt/google-cloud-cli/bin/gke-gcloud-auth-plugin from a machine that has it into ~/.local/bin"
  return 0
}

# git-lfs: the package plus the user filters. The real work is git_lfs_setup (install/25-git.sh, tier 1, because the
# stowed global hooks make every push fail without git-lfs); this repeats it idempotently.
_devtools_git_lfs() {
  git_lfs_setup
}

_uv_tool_present() {
  NO_COLOR=1 uv tool list 2>/dev/null | grep -q "^$1 "
}

_devtools_uv_tools() {
  if ! command -v uv >/dev/null 2>&1; then
    warn "uv missing: skipping uv tools ($DEVTOOLS_UV_TOOLS)"
    return 0
  fi
  for _ut in $DEVTOOLS_UV_TOOLS; do
    if _uv_tool_present "$_ut"; then
      log "present: uv tool $_ut"
    else
      log "uv tool install $_ut"
      uv tool install "$_ut" || warn "failed: uv tool $_ut"
    fi
  done
}

# Inbound ssh (system unit). authorized_keys itself arrives through the secrets bundle.
# Inbound ssh is key-only: the drop-in is written BEFORE the service is enabled, and if it cannot be written sshd is
# left off (fail closed). ~/.ssh/authorized_keys arrives through the secrets bundle. DEVTOOLS_SSHD=0 skips all of it.
_devtools_sshd_harden() {
  _sd=${SSHD_DROPIN_DIR:-/etc/ssh/sshd_config.d}
  _sf="$_sd/10-dotfiles-hardening.conf"
  if [ -f "$_sf" ] && grep -q '^PasswordAuthentication no' "$_sf" 2>/dev/null; then return 0; fi
  _SSHD_WRITTEN=1
  sudo mkdir -p "$_sd" 2>/dev/null || pkexec mkdir -p "$_sd" 2>/dev/null || return 1
  printf '%s\n' '# written by dotfiles install/65-devtools.sh: key-only inbound ssh' \
    'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PermitRootLogin no' \
    | sudo tee "$_sf" >/dev/null 2>&1 || return 1
}

# Apply and VERIFY the key-only drop-in on a running sshd: validate the config, reload, then read the effective
# settings back (`sshd -T`). A positive "passwordauthentication yes" turns sshd off again (fail closed).
_devtools_sshd_verify() {
  if ! sudo sshd -t 2>/dev/null; then
    warn "sshd -t rejects the configuration: not reloading; fix /etc/ssh/sshd_config(.d) (sshd left as is)"
    return 0
  fi
  if [ "${_SSHD_WRITTEN:-}" = 1 ] && [ "${_SSHD_WAS_ACTIVE:-}" = 1 ]; then
    sudo systemctl reload sshd.service 2>/dev/null || sudo systemctl restart sshd.service 2>/dev/null || \
      warn "could not reload sshd; the key-only setting applies after: sudo systemctl restart sshd.service"
  fi
  _eff=$(sudo sshd -T 2>/dev/null) || { warn "could not read the effective sshd settings (sshd -T); verify PasswordAuthentication manually"; return 0; }
  if printf '%s\n' "$_eff" | grep -qix 'passwordauthentication yes'; then
    warn "sshd still allows password logins (another config wins); disabling sshd.service"
    sudo systemctl disable --now sshd.service 2>/dev/null || pkexec systemctl disable --now sshd.service 2>/dev/null || true
    return 0
  fi
  if printf '%s\n' "$_eff" | grep -qix 'passwordauthentication no'; then
    log "sshd verified key-only (passwordauthentication no)"
  else
    warn "could not confirm PasswordAuthentication in sshd -T output; verify manually"
  fi
}

_devtools_sshd() {
  if [ "${DEVTOOLS_SSHD:-1}" = 0 ]; then log "skip: sshd (DEVTOOLS_SSHD=0)"; return 0; fi
  _repo_add openssh
  _SSHD_WRITTEN=; _SSHD_WAS_ACTIVE=
  if ! _devtools_sshd_harden; then
    warn "could not write the key-only sshd drop-in; sshd NOT enabled (fix permissions, or DEVTOOLS_SSHD=0 to skip)"
    return 0
  fi
  if systemctl is-enabled --quiet sshd.service 2>/dev/null && systemctl is-active --quiet sshd.service 2>/dev/null; then
    log "present: sshd.service enabled and active"
    _SSHD_WAS_ACTIVE=1
  else
    log "enabling sshd.service (key-only drop-in: PasswordAuthentication no, PermitRootLogin no)"
    sudo systemctl enable --now sshd.service 2>/dev/null || \
      pkexec systemctl enable --now sshd.service 2>/dev/null || \
      { warn "enable sshd manually: sudo systemctl enable --now sshd.service"; return 0; }
  fi
  _devtools_sshd_verify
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
  # clang/llvm/just/git-lfs/speedtest-cli, then the GKE auth plugin check (see _devtools_gke_plugin)
  _devtools_pkgs || warn "devtools group failed: packages"
  _devtools_gke_plugin || warn "devtools group failed: gke plugin"
  _devtools_git_lfs || warn "devtools group failed: git-lfs"
  _devtools_uv_tools || warn "devtools group failed: uv tools"
  _devtools_sshd || warn "devtools group failed: sshd"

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
  log "k8s play: minikube start --driver=docker ; GKE: gcloud-use <config> && kubectl get pods -A"
}
