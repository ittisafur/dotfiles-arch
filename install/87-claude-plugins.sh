# shellcheck shell=sh
# Install important Claude Code plugins + skills (user scope, persists in ~/.claude).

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
"

_plugin_installed() {
  # claude plugin list --json when available; fall back to settings/enabledPlugins
  if claude plugin list --json 2>/dev/null | grep -q "\"$1\""; then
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
  # -y for non-interactive; --scope user persists across projects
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

  # Official marketplace (usually auto-added; ensure it exists)
  log "ensuring claude-plugins-official marketplace"
  claude plugin marketplace add anthropics/claude-plugins-official 2>/dev/null || \
    log "official marketplace already present (or add failed quietly)"

  # Community marketplace (optional extras)
  log "ensuring claude-plugins-community marketplace"
  claude plugin marketplace add anthropics/claude-plugins-community 2>/dev/null || \
    log "community marketplace already present (or add failed quietly)"

  # Anthropic skills repo as marketplace when available
  claude plugin marketplace add anthropics/skills 2>/dev/null || true

  claude plugin marketplace update 2>/dev/null || warn "marketplace update failed"

  for _p in $CLAUDE_OFFICIAL_PLUGINS; do
    [ -z "$_p" ] && continue
    _install_plugin "$_p" claude-plugins-official
  done

  # Keep claude-mem enabled if present (installed by 85-claude-mem.sh)
  if [ -f "$HOME/.claude/settings.json" ]; then
    log "claude settings: $HOME/.claude/settings.json"
  fi

  # Symlink Omarchy agent skills into Claude skills dir
  for _skill in omarchy diagnose-crash; do
    _src="/usr/share/omarchy/default/agents/skills/$_skill"
    _dst="$HOME/.claude/skills/$_skill"
    if [ -d "$_src" ] && [ ! -e "$_dst" ]; then
      ln -s "$_src" "$_dst"
      log "linked Claude skill: $_skill"
    fi
  done

  log "listing installed plugins"
  claude plugin list 2>/dev/null || true
}
