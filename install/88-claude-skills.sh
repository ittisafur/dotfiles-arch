# shellcheck shell=sh
# Dedicated module: Anthropic Agent Skills (document + example + API packs).
# Same pattern as 85-claude-mem.sh — one important capability per install file.

# Marketplace plugins from anthropics/skills (registered as anthropic-agent-skills).
CLAUDE_SKILL_PLUGINS="
document-skills@anthropic-agent-skills
example-skills@anthropic-agent-skills
claude-api@anthropic-agent-skills
academy-guide@anthropic-agent-skills
"

_skill_plugin_present() {
  _spec=$1
  _name=${_spec%%@*}
  if claude plugin list 2>/dev/null | grep -Eq "(^|[[:space:]])${_name}@"; then
    return 0
  fi
  if [ -f "$HOME/.claude/settings.json" ] && grep -q "$_name" "$HOME/.claude/settings.json" 2>/dev/null; then
    return 0
  fi
  return 1
}

_install_skill_plugin() {
  _spec=$1
  if _skill_plugin_present "$_spec"; then
    log "skill plugin present: $_spec"
    return 0
  fi
  log "skill plugin: $_spec"
  claude plugin install -y --scope user "$_spec" 2>/dev/null || \
    claude plugin i -y -s user "$_spec" || \
    warn "failed: $_spec"
}

install_claude_skills() {
  if ! command -v claude >/dev/null 2>&1; then
    warn "claude CLI missing — skip Anthropic skills"
    return 0
  fi

  ensure_dir "$HOME/.claude/skills"
  ensure_dir "$HOME/.claude/plugins"

  log "ensuring anthropic-agent-skills marketplace"
  claude plugin marketplace add anthropics/skills 2>/dev/null || \
    log "anthropic-agent-skills marketplace already present"
  claude plugin marketplace update 2>/dev/null || true

  for _p in $CLAUDE_SKILL_PLUGINS; do
    [ -z "$_p" ] && continue
    _install_skill_plugin "$_p"
  done

  log "Anthropic skill plugins:"
  claude plugin list 2>/dev/null | grep -E 'document-skills|example-skills|claude-api|academy-guide' || true
}
