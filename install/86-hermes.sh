# shellcheck shell=sh
# Full Hermes Agent setup: desktop + CLI, config prefs, skills, default agent.

# Keys we may copy from ~/.env into ~/.hermes/.env when present (values never logged).
HERMES_ENV_KEYS="
OPENROUTER_API_KEY
ANTHROPIC_API_KEY
OPENAI_API_KEY
GITHUB_TOKEN
EXA_API_KEY
FIRECRAWL_API_KEY
TAVILY_API_KEY
VOICE_TOOLS_OPENAI_KEY
GROQ_API_KEY
"

# Hub skills worth installing for daily Hermes use (identifier = owner/repo/skill).
HERMES_HUB_SKILLS="
anthropics/skills/pdf
anthropics/skills/docx
anthropics/skills/pptx
anthropics/skills/xlsx
anthropics/skills/frontend-design
anthropics/skills/mcp-builder
anthropics/skills/webapp-testing
anthropics/skills/skill-creator
"

_hermes_env_get() {
  # Read KEY=value from a dotenv file without sourcing (safe for comments).
  _file=$1
  _key=$2
  [ -f "$_file" ] || return 1
  # shellcheck disable=SC2002
  _line=$(grep -E "^${_key}=" "$_file" 2>/dev/null | tail -n1) || return 1
  [ -n "$_line" ] || return 1
  printf '%s\n' "${_line#*=}"
}

_hermes_env_set_if_empty() {
  _dest=$1
  _key=$2
  _val=$3
  [ -n "$_val" ] || return 0
  ensure_dir "$(dirname "$_dest")"
  touch "$_dest"
  chmod 600 "$_dest" 2>/dev/null || true
  if grep -Eq "^${_key}=" "$_dest" 2>/dev/null; then
    _cur=$(_hermes_env_get "$_dest" "$_key" || true)
    case "$_cur" in
      ""|your_*|changeme*|TODO*|REPLACE*)
        # Replace empty / placeholder
        if command -v sed >/dev/null 2>&1; then
          # Escape sed delimiter
          _esc=$(printf '%s' "$_val" | sed 's/[\/&]/g')
          sed -i "s/^${_key}=.*/${_key}=${_esc}/" "$_dest"
          log "hermes .env: refreshed $_key from ~/.env"
        fi
        ;;
      *)
        log "hermes .env: keep existing $_key"
        ;;
    esac
  else
    printf '%s=%s\n' "$_key" "$_val" >>"$_dest"
    log "hermes .env: added $_key from ~/.env"
  fi
}

_hermes_apply_preferences() {
  _prefs="${1:-}"
  if [ -z "$_prefs" ]; then
    if [ -n "${DOTFILES_ROOT:-}" ] && [ -f "$DOTFILES_ROOT/hermes/preferences.yaml" ]; then
      _prefs="$DOTFILES_ROOT/hermes/preferences.yaml"
    else
      _prefs=""
    fi
  fi
  [ -n "$_prefs" ] && [ -f "$_prefs" ] || {
    warn "missing Hermes preferences.yaml (set DOTFILES_ROOT)"
    return 0
  }
  need_cmd hermes

  # Migrate schema non-interactively
  log "hermes config migrate"
  printf 'n\n' | hermes config migrate >/dev/null 2>&1 || \
    hermes config migrate </dev/null >/dev/null 2>&1 || \
    warn "hermes config migrate reported issues (continuing)"

  # Apply known scalar prefs via hermes config set (ignore failures for unknown keys).
  # Using a small explicit list keeps us independent of YAML parsers.
  hermes config set model.default anthropic/claude-opus-4.6 2>/dev/null || true
  hermes config set model.provider auto 2>/dev/null || true
  hermes config set agent.max_turns 500 2>/dev/null || true
  hermes config set memory.memory_enabled true 2>/dev/null || true
  hermes config set memory.user_profile_enabled true 2>/dev/null || true
  hermes config set terminal.backend local 2>/dev/null || true
  hermes config set terminal.timeout 180 2>/dev/null || true
  hermes config set display.streaming true 2>/dev/null || true
  hermes config set display.show_reasoning false 2>/dev/null || true
  hermes config set display.skin omarchy 2>/dev/null || true
  hermes config set updates.check true 2>/dev/null || true
  hermes config set stt.enabled true 2>/dev/null || true
  hermes config set compression.enabled true 2>/dev/null || true
  log "applied Hermes preferences from $_prefs"
}

_hermes_sync_secrets() {
  HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
  _henv="$HERMES_HOME/.env"
  _uenv="$HOME/.env"
  [ -f "$_uenv" ] || {
    log "no ~/.env yet — skip Hermes secret sync (fill OPENROUTER_API_KEY later)"
    return 0
  }
  for _k in $HERMES_ENV_KEYS; do
    [ -z "$_k" ] && continue
    _v=$(_hermes_env_get "$_uenv" "$_k" || true)
    [ -n "$_v" ] || continue
    _hermes_env_set_if_empty "$_henv" "$_k" "$_v"
  done
}

_hermes_link_skills() {
  HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
  ensure_dir "$HERMES_HOME/skills"

  for _skill in omarchy diagnose-crash; do
    _src="/usr/share/omarchy/default/agents/skills/$_skill"
    _dst="$HERMES_HOME/skills/$_skill"
    if [ -d "$_src" ]; then
      ln -sfn "$_src" "$_dst"
      log "linked Hermes skill: $_skill"
    fi
  done

  if [ -d "$HOME/.claude/skills" ]; then
    for _s in "$HOME/.claude/skills"/*; do
      [ -e "$_s" ] || continue
      _name=$(basename "$_s")
      case "$_name" in
        omarchy|diagnose-crash) continue ;;
      esac
      _dst="$HERMES_HOME/skills/$_name"
      [ -e "$_dst" ] || ln -s "$_s" "$_dst"
    done
  fi
}

_hermes_install_hub_skills() {
  need_cmd hermes
  for _id in $HERMES_HUB_SKILLS; do
    [ -z "$_id" ] && continue
    _short=${_id##*/}
    if hermes skills list 2>/dev/null | grep -qi "$_short"; then
      log "hermes skill present: $_short"
      continue
    fi
    log "hermes skill: $_id"
    hermes skills install -y "$_id" 2>/dev/null || \
      hermes skills install --yes "$_id" 2>/dev/null || \
      warn "hermes skill install failed: $_id"
  done
}

# Put `hermes` on PATH when Omarchy left the binary only under ~/.hermes (common when
# `omarchy install hermes cli --now` fails the optional Node/browser npm step after uv succeeds).
_hermes_ensure_cli() {
  HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
  export PATH="$HOME/.local/bin:$PATH"
  if command -v hermes >/dev/null 2>&1; then
    return 0
  fi
  _bin=
  for _c in \
    "$HERMES_HOME/hermes-agent/venv/bin/hermes" \
    "$HERMES_HOME/hermes-agent/.venv/bin/hermes" \
    "$HERMES_HOME/bin/hermes"
  do
    if [ -x "$_c" ]; then _bin=$_c; break; fi
  done
  [ -n "$_bin" ] || return 1
  ensure_dir "$HOME/.local/bin"
  ln -sfn "$_bin" "$HOME/.local/bin/hermes"
  log "linked ~/.local/bin/hermes -> $_bin"
  command -v hermes >/dev/null 2>&1
}

install_hermes() {
  need_cmd omarchy

  # Install Hermes Desktop + self-updating agent runtime (provides `hermes`).
  # Omarchy's installer can exit non-zero when optional Node browser deps npm-timeout
  # even after the Python agent (uv) installed cleanly — recover from that.
  if command -v hermes >/dev/null 2>&1 && omarchy install hermes cli --check >/dev/null 2>&1; then
    log "Hermes CLI already healthy"
  else
    log "installing Hermes Desktop + CLI (omarchy install hermes cli --now)"
    if ! omarchy install hermes cli --now; then
      warn "Hermes install failed; retrying once in 10s"
      sleep 10
      omarchy install hermes cli --now || true
      if _hermes_ensure_cli; then
        warn "omarchy hermes install reported failure (often npm browser tools); continuing with local CLI"
      else
        die "Hermes install failed and no hermes binary under ~/.hermes"
      fi
    fi
  fi

  if ! pacman -Q hermes-desktop >/dev/null 2>&1; then
    log "pkg: hermes-desktop"
    omarchy pkg add hermes-desktop || warn "hermes-desktop package missing"
  else
    log "present: hermes-desktop"
  fi

  HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
  ensure_dir "$HERMES_HOME"
  ensure_dir "$HERMES_HOME/skills"
  ensure_dir "$HOME/.config/omarchy/defaults"

  export PATH="$HOME/.local/bin:$PATH"
  _hermes_ensure_cli || true
  need_cmd hermes

  _hermes_apply_preferences "$DOTFILES_ROOT/hermes/preferences.yaml"
  _hermes_sync_secrets
  _hermes_link_skills
  _hermes_install_hub_skills

  # Persist managed bootstrap marker (no secrets)
  _prefs_path="${DOTFILES_ROOT:-}/hermes/preferences.yaml"
  [ -f "$_prefs_path" ] || _prefs_path="hermes/preferences.yaml (in dotfiles repo)"
  cat >"$HERMES_HOME/omarchy-bootstrap.json" <<EOF
{
  "managed_by": "dotfiles-arch/install/86-hermes.sh",
  "preferences": "$_prefs_path",
  "skills_dir": "$HERMES_HOME/skills",
  "cli": "hermes",
  "desktop": "hermes-desktop",
  "default_agent_file": "$HOME/.config/omarchy/defaults/agent",
  "notes": "Update: hermes update. Launch: SUPER+SHIFT+H / hermes-desktop. Secrets: ~/.env → ~/.hermes/.env"
}
EOF
  log "wrote $HERMES_HOME/omarchy-bootstrap.json"

  # Bash helpers
  if [ -f "$DOTFILES_ROOT/bash/.config/bash/aliases.sh" ]; then
    if ! grep -Fq 'hermes-desktop' "$DOTFILES_ROOT/bash/.config/bash/aliases.sh"; then
      printf '\nalias hermes-ui='\''hermes-desktop'\''\n' >>"$DOTFILES_ROOT/bash/.config/bash/aliases.sh"
    fi
    if ! grep -Fq "alias hermes-doc=" "$DOTFILES_ROOT/bash/.config/bash/aliases.sh"; then
      printf "alias hermes-doc='hermes doctor'\n" >>"$DOTFILES_ROOT/bash/.config/bash/aliases.sh"
    fi
  fi

  # CLI default agent is cursor-agent (stowed). Only force hermes when HERMES_DEFAULT=1.
  # Hermes remains the GUI (hermes-desktop / SUPER+SHIFT+H).
  if [ "${HERMES_DEFAULT:-0}" = "1" ]; then
    if [ -L "$HOME/.config/omarchy/defaults/agent" ]; then
      log "HERMES_DEFAULT=1 but agent file is stowed: $(cat "$HOME/.config/omarchy/defaults/agent" 2>/dev/null)"
    else
      ensure_dir "$HOME/.config/omarchy/defaults"
      printf 'hermes\n' >"$HOME/.config/omarchy/defaults/agent"
      log "set ~/.config/omarchy/defaults/agent -> hermes (HERMES_DEFAULT=1)"
    fi
    if [ -n "${DOTFILES_ROOT:-}" ] && [ -d "$DOTFILES_ROOT/omarchy" ]; then
      ensure_dir "$DOTFILES_ROOT/omarchy/.config/omarchy/defaults"
      printf 'hermes\n' >"$DOTFILES_ROOT/omarchy/.config/omarchy/defaults/agent"
    fi
  else
    log "Omarchy CLI default agent left as cursor-agent (Hermes = GUI only)"
  fi

  log "hermes: $(hermes --version 2>/dev/null | head -n1 || printf 'ok')"
  log "config: $(hermes config path 2>/dev/null || printf '%s' "$HERMES_HOME/config.yaml")"
}
