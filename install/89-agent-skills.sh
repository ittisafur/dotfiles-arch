# shellcheck shell=sh
# Dedicated module: cross-link Omarchy + Cursor agent skills into every agent home.
# Complements 85-hindsight / 86-hermes / 88-claude-skills.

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

# Reinstall the `npx skills` skills that a new machine lacks. `bak adopt learnings` leaves the manifest that the old machine wrote
# from `npx skills`' own lock file (names + source + the agents it last linked) in <bak state>/restored/agent-skills.
# Best effort: skipped when there is no manifest, npx or python3; a failing source only warns; a skill that is already present is
# never reinstalled (present = ~/.agents/skills/<name> or ~/.claude/skills/<name> exists, also as a symlink).
#   AGENT_SKILLS_NPX=0           never run npx (the manifest is only reported)
#   AGENT_SKILLS_TIMEOUT=180     seconds allowed per source (one attempt each: offline must not stall the installer)
_skills_manifest() {
  printf '%s' "${AGENT_SKILLS_MANIFEST:-${BAK_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/bak}/restored/agent-skills/skills-manifest.json}"
}

_skill_present() {
  [ -e "$HOME/.agents/skills/$1" ] || [ -L "$HOME/.agents/skills/$1" ] || [ -e "$HOME/.claude/skills/$1" ] || [ -L "$HOME/.claude/skills/$1" ]
}

install_npx_skills() {
  _man=$(_skills_manifest)
  if [ ! -r "$_man" ]; then
    log "npx skills: no restored manifest ($_man); nothing to reinstall"
    return 0
  fi
  if [ "${AGENT_SKILLS_NPX:-1}" = 0 ]; then
    log "npx skills: AGENT_SKILLS_NPX=0; manifest left alone ($_man)"
    return 0
  fi
  if ! command -v npx >/dev/null 2>&1; then
    warn "npx skills: npx not installed; skills in $_man were not reinstalled (re-run this module after installing node)"
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    warn "npx skills: python3 not installed; cannot read $_man"
    return 0
  fi
  # one line per skill: "<install target>\t<name>"; first line "agents\t<a> <b>..."
  _rows=$(python3 -I - "$_man" <<'PYEOF' 2>/dev/null
import json, re, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
ok = re.compile(r'^[A-Za-z0-9._@:/+~-]+$')
agents = [a for a in d.get('agents', []) if isinstance(a, str) and re.match(r'^[a-z0-9-]+$', a)]
print('agents\t' + ' '.join(agents))
for e in d.get('skills', []):
    n = e.get('name', ''); t = e.get('source', '')
    if e.get('sourceType') != 'github' and e.get('sourceUrl'): t = e['sourceUrl']
    if ok.match(n or ' ') and ok.match(t or ' '): print('%s\t%s' % (t, n))
PYEOF
  ) || { warn "npx skills: cannot read $_man (invalid JSON?); nothing reinstalled"; return 0; }
  _agents=$(printf '%s\n' "$_rows" | sed -n 's/^agents\t//p')
  _targets=$(printf '%s\n' "$_rows" | grep -v '^agents' | cut -f1 | sort -u)
  _nfail=0
  _ninst=0
  for _t in $_targets; do
    set --
    _names=
    while IFS="$(printf '\t')" read -r _tt _n; do
      [ "$_tt" = "$_t" ] || continue
      _skill_present "$_n" && continue
      set -- "$@" --skill "$_n"
      _names="$_names $_n"
    done <<EOF_ROWS
$(printf '%s\n' "$_rows" | grep -v '^agents')
EOF_ROWS
    [ "$#" -gt 0 ] || continue
    log "npx skills: reinstalling from $_t:$_names"
    if _run_skills_add "$_t" "$_agents" "$@"; then
      _ninst=$((_ninst + 1))
    else
      _nfail=$((_nfail + 1))
      warn "npx skills: could not reinstall from $_t (offline?). By hand: npx skills add $_t -g -y$(printf ' --skill %s' $_names)"
    fi
  done
  log "npx skills: $_ninst source(s) reinstalled, $_nfail failed (failures are not fatal)"
  return 0
}

_run_skills_add() { # target "agents or empty" --skill n ...
  _tg=$1
  _ag=$2
  shift 2
  if [ -n "$_ag" ]; then
    # shellcheck disable=SC2086
    set -- -a $_ag "$@"
  fi
  if command -v timeout >/dev/null 2>&1; then
    timeout "${AGENT_SKILLS_TIMEOUT:-180}" npx --yes skills add "$_tg" -g -y "$@" </dev/null
  else
    npx --yes skills add "$_tg" -g -y "$@" </dev/null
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

  install_npx_skills || warn "npx skills reinstall step failed"

  log "agent skill dirs ready"
}
