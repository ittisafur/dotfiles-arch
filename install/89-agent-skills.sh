# shellcheck shell=sh
# Dedicated module: cross-link Omarchy + Cursor agent skills into every agent home.
# Complements 85-claude-mem / 86-hermes / 88-claude-skills.

# Agent skill directories we keep in sync (create + symlink into).
AGENT_SKILL_DIRS="
$HOME/.agents/skills
$HOME/.claude/skills
$HOME/.codex/skills
$HOME/.pi/agent/skills
$HOME/.hermes/skills
"

# Omarchy-shipped skills (always required on this distro).
OMARCHY_SKILLS="omarchy diagnose-crash"

# High-value Cursor skills to mirror into Claude/Hermes when present under ~/.cursor/skills-cursor.
CURSOR_SKILL_MIRROR="
create-rule
create-skill
create-hook
sdk
review-bugbot
review-security
loop
share
statusline
"

_link_skill() {
  _src=$1
  _dst=$2
  [ -e "$_src" ] || return 0
  ensure_dir "$(dirname "$_dst")"
  if [ -L "$_dst" ] || [ ! -e "$_dst" ]; then
    ln -sfn "$_src" "$_dst"
    log "skill link: $_dst -> $_src"
  else
    log "skill keep (not a link): $_dst"
  fi
}

install_agent_skills() {
  for _dir in $AGENT_SKILL_DIRS; do
    ensure_dir "$_dir"
  done

  for _skill in $OMARCHY_SKILLS; do
    _src="/usr/share/omarchy/default/agents/skills/$_skill"
    [ -d "$_src" ] || continue
    for _dir in $AGENT_SKILL_DIRS; do
      _link_skill "$_src" "$_dir/$_skill"
    done
  done

  _cursor_root="$HOME/.cursor/skills-cursor"
  if [ -d "$_cursor_root" ]; then
    for _name in $CURSOR_SKILL_MIRROR; do
      [ -z "$_name" ] && continue
      _src="$_cursor_root/$_name"
      [ -e "$_src" ] || continue
      for _dir in "$HOME/.claude/skills" "$HOME/.hermes/skills" "$HOME/.agents/skills"; do
        _link_skill "$_src" "$_dir/$_name"
      done
    done
  fi

  # Also expose Claude-Mem how-it-works / learn skills if the marketplace shipped them
  _cmem="$HOME/.claude/plugins/marketplaces/thedotmack/plugin/skills"
  if [ -d "$_cmem" ]; then
    for _s in "$_cmem"/*; do
      [ -d "$_s" ] || continue
      _name=$(basename "$_s")
      _link_skill "$_s" "$HOME/.claude/skills/$_name"
      _link_skill "$_s" "$HOME/.hermes/skills/$_name"
    done
  fi

  # Personal skills repo (Claude / Codex / Cursor / .agents)
  _personal="$HOME/Projects/agent-skills"
  if [ -x "$_personal/link-skills.sh" ]; then
    "$_personal/link-skills.sh" || warn "personal agent-skills link failed"
  elif [ -d "$_personal/skills" ]; then
    for _s in "$_personal/skills"/*; do
      [ -d "$_s" ] || continue
      [ -f "$_s/SKILL.md" ] || continue
      _name=$(basename "$_s")
      for _dir in $AGENT_SKILL_DIRS "$HOME/.cursor/skills"; do
        _link_skill "$_s" "$_dir/$_name"
      done
    done
  fi

  log "agent skill dirs ready"
}
