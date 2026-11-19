# shellcheck shell=sh
# Shared Neovim Jupyter venv for molten/jupytext + CLI jupyter-lab.

MOLTEN_VENV="${HOME}/.local/share/nvim/molten-venv"

install_jupyter() {
  need_cmd uv

  if [ ! -x "$MOLTEN_VENV/bin/python" ]; then
    log "creating molten-venv at $MOLTEN_VENV"
    uv venv "$MOLTEN_VENV" --python 3.13 || uv venv "$MOLTEN_VENV"
  else
    log "present: $MOLTEN_VENV"
  fi

  log "installing molten Jupyter packages"
  uv pip install --python "$MOLTEN_VENV/bin/python" \
    pynvim jupyter ipykernel jupytext nbformat notebook jupyterlab \
    || die "molten-venv pip install failed"

  # uv venvs often omit the pip console script; jupytext.nvim's build() calls bin/pip.
  if [ ! -x "$MOLTEN_VENV/bin/pip" ]; then
    uv pip install --python "$MOLTEN_VENV/bin/python" pip >/dev/null 2>&1 || true
  fi
  if [ ! -x "$MOLTEN_VENV/bin/pip" ]; then
    cat >"$MOLTEN_VENV/bin/pip" <<'EOF'
#!/bin/sh
exec "$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)/python" -m pip "$@"
EOF
    chmod +x "$MOLTEN_VENV/bin/pip"
    log "wrote molten-venv pip shim"
  fi

  "$MOLTEN_VENV/bin/python" -m ipykernel install \
    --user --name python3 --display-name "Python 3 (molten)" \
    >/dev/null 2>&1 \
    && log "kernelspec python3 registered" \
    || warn "ipykernel install failed"

  # Readable Markdown output in Neovim/Molten (applies to every kernel, incl. project .venvs).
  _ipy_src="$DOTFILES_ROOT/install/ipython-nvim-markdown.py"
  [ -f "$_ipy_src" ] || _ipy_src="$INSTALL_DIR/ipython-nvim-markdown.py"
  if [ -f "$_ipy_src" ]; then
    ensure_dir "$HOME/.ipython/profile_default/startup"
    cp -f "$_ipy_src" "$HOME/.ipython/profile_default/startup/10-nvim-markdown.py"
    log "installed ipython startup: Markdown output for nvim"
  else
    warn "ipython-nvim-markdown.py missing; Markdown output stays raw in nvim"
  fi

  ensure_dir "$HOME/.local/bin"
  ln -sfn "$MOLTEN_VENV/bin/jupyter" "$HOME/.local/bin/jupyter"
  ln -sfn "$MOLTEN_VENV/bin/jupyter-lab" "$HOME/.local/bin/jupyter-lab"
  ln -sfn "$MOLTEN_VENV/bin/jupyter-notebook" "$HOME/.local/bin/jupyter-notebook"
  log "linked jupyter / jupyter-lab / jupyter-notebook → ~/.local/bin"

  if "$MOLTEN_VENV/bin/python" -c "import pynvim, ipykernel, jupytext" 2>/dev/null; then
    log "molten-venv imports OK"
  else
    warn "molten-venv import check failed"
  fi
}
