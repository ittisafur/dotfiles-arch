# shellcheck shell=sh
# Dedicated module: important Claude Code plugins (user scope).
# Skills packs live in 88-claude-skills.sh; memory in 85-claude-mem.sh.

# Official Anthropic marketplace plugins we always want on a fresh machine.
CLAUDE_OFFICIAL_PLUGINS="
commit-commands
feature-dev
code-review
pr-review-toolkit
frontend-design
security-guidance
skill-creator
claude-md-management
code-simplifier
ralph-loop
typescript-lsp
gopls-lsp
pyright-lsp
rust-analyzer-lsp
lua-lsp
clangd-lsp
plugin-dev
hookify
mcp-server-dev
claude-code-setup
code-modernization
session-report
"

_plugin_installed() {
  if claude plugin list --json 2>/dev/null | grep -q "\"$1\""; then
    return 0
  fi
  if claude plugin list 2>/dev/null | grep -Eq "(^|[[:space:]])${1}@"; then
    return 0
  fi
  if [ -f "$HOME/.claude/settings.json" ] && grep -q "$1" "$HOME/.claude/settings.json" 2>/dev/null; then
    return 0
  fi
  return 1
}

_install_plugin() {
  _name=$1
  _mp=${2:-claude-plugins-official}
  _spec="${_name}@${_mp}"
  if _plugin_installed "$_name" || _plugin_installed "$_spec"; then
    log "plugin present: $_spec"
    return 0
  fi
  log "plugin: $_spec"
  claude plugin install -y --scope user "$_spec" 2>/dev/null || \
    claude plugin i -y -s user "$_spec" || \
    warn "failed: $_spec"
}

install_claude_plugins() {
  if ! command -v claude >/dev/null 2>&1; then
    warn "claude CLI missing — installing via mise/dev-env"
    if command -v mise >/dev/null 2>&1; then
      mise use --global claude@latest || warn "mise claude failed"
    fi
  fi
  need_cmd claude

  ensure_dir "$HOME/.claude/skills"
  ensure_dir "$HOME/.claude/plugins"

  log "ensuring claude-plugins-official marketplace"
  claude plugin marketplace add anthropics/claude-plugins-official 2>/dev/null || \
    log "official marketplace already present (or add failed quietly)"

  log "ensuring claude-plugins-community marketplace"
  claude plugin marketplace add anthropics/claude-plugins-community 2>/dev/null || \
    log "community marketplace already present (or add failed quietly)"

  claude plugin marketplace update 2>/dev/null || warn "marketplace update failed"

  for _p in $CLAUDE_OFFICIAL_PLUGINS; do
    [ -z "$_p" ] && continue
    _install_plugin "$_p" claude-plugins-official
  done

  if [ -f "$HOME/.claude/settings.json" ]; then
    log "claude settings: $HOME/.claude/settings.json"
  fi

  log "listing installed plugins"
  claude plugin list 2>/dev/null || true
}
