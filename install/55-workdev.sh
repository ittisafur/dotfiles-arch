# shellcheck shell=sh
# Tier-1 slices of the dev toolchain, so office repos build within minutes on a new machine.
#   mise-core  node, pnpm, python, uv, go from mise/.config/mise/config.toml (the rest of the
#              tools come later with `devtools` in tier 2: its `mise install` installs everything)
#   docker     docker + compose/buildx, docker.service, docker group (FORCE=1). The same steps run
#              again (idempotent) inside `devtools`.
# Env: MISE_CORE_TOOLS (default "node pnpm python uv go"), MISE_CORE_TIMEOUT seconds (default 900).

install_mise_core() {
  if ! command -v mise >/dev/null 2>&1; then
    _repo_add mise
  fi
  need_cmd mise
  _tools=${MISE_CORE_TOOLS:-node pnpm python uv go}
  log "mise: installing $_tools (versions from ~/.config/mise/config.toml)"
  # shellcheck disable=SC2086
  if command -v timeout >/dev/null 2>&1; then
    timeout "${MISE_CORE_TIMEOUT:-900}" mise install --yes $_tools </dev/null || warn "mise install ($_tools) had errors"
  else
    mise install --yes $_tools </dev/null || warn "mise install ($_tools) had errors"
  fi
  mise reshim 2>/dev/null || true
  _missing=""
  for _t in node pnpm python uv go; do
    if mise which "$_t" >/dev/null 2>&1; then log "mise: $_t $(mise current "$_t" 2>/dev/null)"; else warn "mise: $_t not available"; _missing="$_missing $_t"; fi
  done
  if [ -n "$_missing" ]; then
    warn "core tools missing after install:$_missing (re-run: ONLY=mise-core TIER=1 ./install/main.sh)"
    return 1
  fi
}

install_docker() {
  need_cmd omarchy
  _repo_add docker
  _repo_add docker-compose
  _repo_add docker-buildx
  if ! systemctl is-enabled docker >/dev/null 2>&1 || ! systemctl is-active docker >/dev/null 2>&1; then
    log "enabling + starting docker.service"
    sudo systemctl enable --now docker 2>/dev/null || \
      pkexec systemctl enable --now docker 2>/dev/null || \
      warn "enable docker manually: sudo systemctl enable --now docker"
  else
    log "docker.service enabled + active"
  fi
  _docker_bad=""
  systemctl is-enabled docker >/dev/null 2>&1 || _docker_bad="not enabled"
  systemctl is-active docker >/dev/null 2>&1 || _docker_bad="${_docker_bad:+$_docker_bad, }not active"
  # _in_docker_group_configured comes from 65-devtools.sh (sourced by main.sh).
  if _in_docker_group_configured; then
    log "user already in docker group"
  elif [ -n "${FORCE:-}" ]; then
    log "FORCE=1: adding $USER to docker group (sudoless docker after the next login)"
    sudo usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || \
      pkexec usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || \
      warn "could not add user to docker group"
    command -v omarchy-state >/dev/null 2>&1 && omarchy-state set reboot-required 2>/dev/null || true
  else
    warn "not in docker group — run with FORCE=1 or: omarchy setup security sudoless docker"
  fi
  if [ -n "$_docker_bad" ]; then
    warn "docker.service $_docker_bad (sudo systemctl enable --now docker)"
    return 1
  fi
}
