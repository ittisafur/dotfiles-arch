#!/bin/sh
# Omarchy fresh-install bootstrap for ~/dotfiles (dotfiles-arch).
# Usage:
#   FORCE=1 ./install/main.sh
#   SKIP="apps bengali" ./install/main.sh
#   HERMES_DEFAULT=1 FORCE=1 ./install/main.sh   # set Omarchy default agent to hermes (else cursor-agent)
#
# Dedicated agent modules (same pattern as claude-mem):
#   85-claude-mem.sh       persistent memory
#   86-hermes.sh           Hermes Agent full setup + config
#   87-claude-plugins.sh   Claude Code workflow / LSP plugins
#   88-claude-skills.sh    Anthropic document + example skill packs
#   89-agent-skills.sh     cross-link Omarchy/Cursor skills into every agent

set -eu

INSTALL_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$INSTALL_DIR/.." && pwd)
export DOTFILES_ROOT INSTALL_DIR

# shellcheck disable=SC1091
. "$INSTALL_DIR/lib.sh"
. "$INSTALL_DIR/10-deps.sh"
. "$INSTALL_DIR/15-dirs.sh"
. "$INSTALL_DIR/20-dotfiles.sh"
. "$INSTALL_DIR/30-hypr.sh"
. "$INSTALL_DIR/40-bar.sh"
. "$INSTALL_DIR/50-tokens.sh"
. "$INSTALL_DIR/60-apps.sh"
. "$INSTALL_DIR/61-trackers.sh"
. "$INSTALL_DIR/63-tailscale.sh"
. "$INSTALL_DIR/64-remote-wsl.sh"
. "$INSTALL_DIR/62-passwords.sh"
. "$INSTALL_DIR/65-devtools.sh"
. "$INSTALL_DIR/66-jupyter.sh"
. "$INSTALL_DIR/67-gcloud.sh"
. "$INSTALL_DIR/70-bash.sh"
. "$INSTALL_DIR/80-bengali.sh"
. "$INSTALL_DIR/85-claude-mem.sh"
. "$INSTALL_DIR/86-hermes.sh"
. "$INSTALL_DIR/87-claude-plugins.sh"
. "$INSTALL_DIR/88-claude-skills.sh"
. "$INSTALL_DIR/89-agent-skills.sh"
. "$INSTALL_DIR/90-postgres.sh"
. "$INSTALL_DIR/91-mysql.sh"

log "DOTFILES_ROOT=$DOTFILES_ROOT"
log "SKIP=${SKIP:-<none>}"

if ! should_skip deps; then log "==> deps"; install_deps; else log "skip: deps"; fi
if ! should_skip dirs; then log "==> dirs"; install_dirs; else log "skip: dirs"; fi
if ! should_skip dotfiles; then log "==> dotfiles"; install_dotfiles; else log "skip: dotfiles"; fi
if ! should_skip hypr; then log "==> hypr"; install_hypr; else log "skip: hypr"; fi
if ! should_skip bar; then log "==> bar"; install_bar; else log "skip: bar"; fi
if ! should_skip tokens; then log "==> tokens"; install_tokens; else log "skip: tokens"; fi
if ! should_skip apps; then log "==> apps"; install_apps; else log "skip: apps"; fi
if ! should_skip trackers; then log "==> trackers"; install_trackers; else log "skip: trackers"; fi
if ! should_skip tailscale; then log "==> tailscale"; install_tailscale; else log "skip: tailscale"; fi
if ! should_skip remote-wsl; then log "==> remote-wsl"; install_remote_wsl; else log "skip: remote-wsl"; fi
if ! should_skip passwords; then log "==> passwords"; install_passwords; else log "skip: passwords"; fi
if ! should_skip devtools; then log "==> devtools"; install_devtools; else log "skip: devtools"; fi
if ! should_skip jupyter; then log "==> jupyter"; install_jupyter; else log "skip: jupyter"; fi
if ! should_skip gcloud; then log "==> gcloud"; install_gcloud; else log "skip: gcloud"; fi
if ! should_skip bash; then log "==> bash"; install_bash; else log "skip: bash"; fi
if ! should_skip bengali; then log "==> bengali"; install_bengali; else log "skip: bengali"; fi
if ! should_skip claude-mem; then log "==> claude-mem"; install_claude_mem; else log "skip: claude-mem"; fi
if ! should_skip hermes; then log "==> hermes"; install_hermes; else log "skip: hermes"; fi
if ! should_skip claude-plugins; then log "==> claude-plugins"; install_claude_plugins; else log "skip: claude-plugins"; fi
if ! should_skip claude-skills; then log "==> claude-skills"; install_claude_skills; else log "skip: claude-skills"; fi
if ! should_skip agent-skills; then log "==> agent-skills"; install_agent_skills; else log "skip: agent-skills"; fi
if ! should_skip postgres; then log "==> postgres"; install_postgres; else log "skip: postgres"; fi
if ! should_skip mysql; then log "==> mysql"; install_mysql; else log "skip: mysql"; fi

log "bootstrap complete"
log "next: ./install/test.sh ; SUPER+SHIFT+H Hermes ; SUPER+SHIFT+I Bangla"
