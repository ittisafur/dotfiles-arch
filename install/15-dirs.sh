# shellcheck shell=sh
# Create standard home directories used by aliases and day-to-day work.

# Space-separated relative to $HOME
HOME_DIRS="
Works
Projects
Documents
Downloads
Music
Pictures
Videos
.writeups
.local/bin
.local/share/applications
.config/bash
.tokens
"

install_dirs() {
  for _d in $HOME_DIRS; do
    [ -z "$_d" ] && continue
    _path="$HOME/$_d"
    if [ -d "$_path" ]; then
      log "dir ok: $_path"
    else
      ensure_dir "$_path"
      log "created: $_path"
    fi
  done

  # Secrets: ensure ~/.env exists as a local-only file (never committed).
  if [ ! -f "$HOME/.env" ]; then
    cat >"$HOME/.env" <<'EOF'
# Machine-local secrets — DO NOT COMMIT
# Loaded by ~/.config/bash/rc. Prefer KEY=value lines.
# Example:
# OPENAI_API_KEY=
# ANTHROPIC_API_KEY=
EOF
    chmod 600 "$HOME/.env"
    log "created ~/.env (mode 600) — fill with secrets locally"
  else
    chmod 600 "$HOME/.env" 2>/dev/null || true
    log "~/.env present"
  fi

  # Example template lives in the repo (no secrets).
  _example="$DOTFILES_ROOT/.env.example"
  if [ ! -f "$_example" ]; then
    cat >"$_example" <<'EOF'
# Copy to ~/.env (or a project .env) and fill values.
# Never commit real secrets.
# OPENAI_API_KEY=
# ANTHROPIC_API_KEY=
# GITHUB_TOKEN=
# AWS_PROFILE=ittisafur-aws
# AWS_REGION=us-east-1
EOF
    log "wrote $_example"
  fi

  chmod 700 "$HOME/.tokens" 2>/dev/null || true
}
