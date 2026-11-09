# shellcheck shell=bash
# Show install/build progress in real interactive terminals.
# Cursor Agent / some IDEs inject TERM=dumb + NO_COLOR=1 (hides spinners).
# Non-interactive shells and pipes are left alone.

# Only interactive shells with a real tty (progress often goes to stderr).
case $- in
  *i*) ;;
  *) return 0 2>/dev/null || exit 0 ;;
esac
if [[ ! -t 1 && ! -t 2 ]]; then
  return 0 2>/dev/null || exit 0
fi

_progress_term_was_dumb=0
if [[ ${TERM:-} == dumb ]]; then
  _progress_term_was_dumb=1
  export TERM=xterm-256color
fi

# --- Clear hide flags ---
unset NO_COLOR 2>/dev/null || true
unset UV_NO_PROGRESS 2>/dev/null || true
unset PIP_NO_COLOR 2>/dev/null || true

if [[ ${FORCE_COLOR:-} == 0 ]]; then
  unset FORCE_COLOR
fi
if [[ ${CLICOLOR:-} == 0 ]]; then
  unset CLICOLOR
fi

# Accidental CI inheritance from IDE dumb terminals only — keep deliberate CI=1.
if ((_progress_term_was_dumb)); then
  unset CI GITHUB_ACTIONS TF_BUILD 2>/dev/null || true
fi
unset _progress_term_was_dumb

# --- Force progress / color for major toolchains ---
# Generic
export FORCE_COLOR=1
export CLICOLOR_FORCE=1

# GitHub CLI (+ helps git-style TTY progress via gh wrappers)
export GH_FORCE_TTY=1

# Rust / Cargo / rustup
export CARGO_TERM_PROGRESS=always
export CARGO_TERM_COLOR=always
export RUSTUP_TERM_COLOR=always

# .NET (MSBuild terminal logger progress; also respects cleared NO_COLOR)
export MSBUILDTERMINALLOGGER=on

# Node (npm; pnpm/yarn/bun follow TTY + cleared NO_COLOR)
export npm_config_progress=true

# Python
export PIP_PROGRESS_BAR=on
# Go: no dedicated progress env — relies on TTY + cleared NO_COLOR
