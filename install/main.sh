#!/bin/sh
# Omarchy fresh-install bootstrap for ~/dotfiles (dotfiles-arch).
# Usage:
#   FORCE=1 ./install/main.sh
#   SKIP="apps bengali" ./install/main.sh
#
# Modules: deps dirs dotfiles hypr bar tokens apps bash bengali claude-mem postgres

set -eu

INSTALL_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$INSTALL_DIR/.." && pwd)
export DOTFILES_ROOT INSTALL_DIR

# shellcheck disable=SC1091
. "$INSTALL_DIR/lib.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/10-deps.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/15-dirs.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/20-dotfiles.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/30-hypr.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/40-bar.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/50-tokens.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/60-apps.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/65-devtools.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/70-bash.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/80-bengali.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/85-claude-mem.sh"
# shellcheck disable=SC1091
. "$INSTALL_DIR/90-postgres.sh"

log "DOTFILES_ROOT=$DOTFILES_ROOT"
log "SKIP=${SKIP:-<none>}"

if ! should_skip deps; then log "==> deps"; install_deps; else log "skip: deps"; fi
if ! should_skip dirs; then log "==> dirs"; install_dirs; else log "skip: dirs"; fi
if ! should_skip dotfiles; then log "==> dotfiles"; install_dotfiles; else log "skip: dotfiles"; fi
if ! should_skip hypr; then log "==> hypr"; install_hypr; else log "skip: hypr"; fi
if ! should_skip bar; then log "==> bar"; install_bar; else log "skip: bar"; fi
if ! should_skip tokens; then log "==> tokens"; install_tokens; else log "skip: tokens"; fi
if ! should_skip apps; then log "==> apps"; install_apps; else log "skip: apps"; fi
if ! should_skip devtools; then log "==> devtools"; install_devtools; else log "skip: devtools"; fi
if ! should_skip bash; then log "==> bash"; install_bash; else log "skip: bash"; fi
if ! should_skip bengali; then log "==> bengali"; install_bengali; else log "skip: bengali"; fi
if ! should_skip claude-mem; then log "==> claude-mem"; install_claude_mem; else log "skip: claude-mem"; fi
if ! should_skip postgres; then log "==> postgres"; install_postgres; else log "skip: postgres"; fi

log "bootstrap complete"
log "next: ./install/test.sh ; edit ~/.env ; SUPER+SHIFT+I for Bangla/English"
