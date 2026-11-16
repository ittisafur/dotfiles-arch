# shellcheck shell=sh
# Headless Neovim bootstrap: Lazy plugin sync + Mason tools, so the first GUI
# open is not a multi-minute plugin install with red error spam.

install_nvim() {
  need_cmd nvim
  need_cmd git

  if [ ! -f "$HOME/.config/nvim/init.lua" ] && [ ! -f "$HOME/.config/nvim/init.vim" ]; then
    die "nvim config missing (stow lazyvim first via the dotfiles module)"
  fi

  # Jupyter module should have created this; tolerate re-runs / SKIP=jupyter.
  _venv="$HOME/.local/share/nvim/molten-venv"
  if [ -x "$_venv/bin/python" ] && [ ! -x "$_venv/bin/pip" ]; then
    if command -v uv >/dev/null 2>&1; then
      uv pip install --python "$_venv/bin/python" pip >/dev/null 2>&1 || true
    fi
    if [ ! -x "$_venv/bin/pip" ]; then
      cat >"$_venv/bin/pip" <<'EOF'
#!/bin/sh
exec "$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)/python" -m pip "$@"
EOF
      chmod +x "$_venv/bin/pip"
      log "wrote molten-venv pip shim"
    fi
  fi

  _state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
  ensure_dir "$_state"
  _log="$_state/nvim-headless.log"
  : >"$_log"

  log "nvim: Lazy! sync (headless) — first run can take several minutes"
  set +e
  nvim --headless "+Lazy! sync" "+qa" >>"$_log" 2>&1
  _rc=$?
  set -e
  if [ "$_rc" -eq 0 ]; then
    log "Lazy sync OK"
  else
    warn "Lazy sync exit $_rc (see $_log)"
  fi

  # Load mason so LazyVim's ensure_installed list runs, then wait / quit.
  _warmup="$DOTFILES_ROOT/install/nvim-mason-warmup.lua"
  [ -f "$_warmup" ] || _warmup="$INSTALL_DIR/nvim-mason-warmup.lua"
  log "nvim: Mason ensure_installed (headless)"
  set +e
  if [ -f "$_warmup" ]; then
    nvim --headless \
      "+Lazy! load mason.nvim" \
      "+lua dofile([[$_warmup]])" \
      >>"$_log" 2>&1
    _rc=$?
  else
    warn "missing nvim-mason-warmup.lua; skipping Mason warm-up"
    _rc=0
  fi
  set -e
  if [ "$_rc" -eq 0 ]; then
    log "Mason warm-up finished"
  else
    warn "Mason warm-up exit $_rc (see $_log); tools may finish on first GUI open"
  fi

  if [ -d "$HOME/.local/share/nvim/lazy/LazyVim" ] || [ -d "$HOME/.local/share/nvim/lazy/lazy.nvim" ]; then
    log "nvim plugin tree present under ~/.local/share/nvim/lazy"
  else
    warn "nvim lazy plugin tree missing after sync"
  fi
}
