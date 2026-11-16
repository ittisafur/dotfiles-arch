#!/bin/sh
# WSL: clone/pull ~/Projects/agent-skills and symlink into every agent home.
# Invoked from install/wsl/dev-shell.sh (SKIP_AGENT_SKILLS=1 to skip).
# Also runnable alone: sh ~/dotfiles/install/wsl/agent-skills.sh

set -eu

SKILLS_REPO="${HOME}/Projects/agent-skills"
SKILLS_GIT_URL="${AGENT_SKILLS_GIT_URL:-https://github.com/ittisafur/agent-skills.git}"

AGENT_SKILL_DIRS="
${HOME}/.agents/skills
${HOME}/.claude/skills
${HOME}/.codex/skills
${HOME}/.cursor/skills
${HOME}/.hermes/skills
"

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }

_ensure_skill_dirs() {
  for _dir in $AGENT_SKILL_DIRS; do
    mkdir -p "$_dir"
  done
}

_clone_or_pull() {
  mkdir -p "${HOME}/Projects"
  if [ -d "${SKILLS_REPO}/.git" ]; then
    log "present: ${SKILLS_REPO}"
    if git -C "$SKILLS_REPO" status --porcelain 2>/dev/null | grep -q .; then
      warn "agent-skills has local changes — skip pull (use push-skills from Omarchy to overlay)"
    else
      log "git pull --ff-only agent-skills"
      git -C "$SKILLS_REPO" pull --ff-only || warn "git pull failed (continuing with local tree)"
    fi
  elif [ -d "$SKILLS_REPO" ]; then
    warn "${SKILLS_REPO} exists but is not a git checkout — skipping clone"
  else
    log "git clone ${SKILLS_GIT_URL}"
    git clone "$SKILLS_GIT_URL" "$SKILLS_REPO" || {
      warn "clone failed — run install/wsl/push-skills.sh from Omarchy"
      return 1
    }
  fi
  return 0
}

_link_skills() {
  if [ -x "${SKILLS_REPO}/link-skills.sh" ]; then
    log "running link-skills.sh"
    bash "${SKILLS_REPO}/link-skills.sh" || warn "link-skills.sh failed"
    return 0
  fi
  if [ ! -d "${SKILLS_REPO}/skills" ]; then
    warn "no ${SKILLS_REPO}/skills — nothing to link"
    return 0
  fi
  # Fallback linker (mirrors link-skills.sh targets)
  for _s in "${SKILLS_REPO}/skills"/*; do
    [ -d "$_s" ] || continue
    [ -f "${_s}/SKILL.md" ] || continue
    _name=$(basename "$_s")
    for _dir in $AGENT_SKILL_DIRS; do
      mkdir -p "$_dir"
      if [ -L "${_dir}/${_name}" ] || [ ! -e "${_dir}/${_name}" ]; then
        ln -sfn "$_s" "${_dir}/${_name}"
        log "skill link: ${_dir}/${_name}"
      fi
    done
  done
}

_verify() {
  for _name in itti-bootstrap okf-open-knowledge-format; do
    for _dir in \
      "${HOME}/.claude/skills" \
      "${HOME}/.codex/skills" \
      "${HOME}/.cursor/skills" \
      "${HOME}/.hermes/skills" \
      "${HOME}/.agents/skills"; do
      if [ -L "${_dir}/${_name}" ] || [ -d "${_dir}/${_name}" ]; then
        log "ok: ${_dir}/${_name} -> $(readlink "${_dir}/${_name}" 2>/dev/null || echo dir)"
      else
        warn "missing: ${_dir}/${_name}"
      fi
    done
  done
}

main() {
  log "==> wsl agent-skills"
  _ensure_skill_dirs
  _clone_or_pull || true
  _link_skills
  _verify
  log "==> agent-skills done"
  log "  /itti-bootstrap and okf-open-knowledge-format linked for claude/codex/cursor/hermes"
}

main "$@"
