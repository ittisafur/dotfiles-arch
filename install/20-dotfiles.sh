# shellcheck shell=sh
# Ensure repo at ~/dotfiles and stow packages.

# Packages stowed by default (waybar + zsh intentionally excluded — bash only).
STOW_PACKAGES="bin bash lazyvim mise tmux omarchy hyprland gcp-scripts mpv git-hooks neovide"

_stow_package() {
  _pkg=$1
  _target=${2:-$HOME}
  if [ ! -d "$DOTFILES_ROOT/$_pkg" ]; then
    warn "package missing, skip stow: $_pkg"
    return 0
  fi
  log "stow $_pkg -> $_target"
  # Restow if already linked; adopt is avoided — we backup conflicts first.
  _stow_err=$(mktemp)
  stow -d "$DOTFILES_ROOT" -t "$_target" -R "$_pkg" 2>"$_stow_err" || {
    warn "stow conflict for $_pkg; attempting conflict cleanup"
    # shellcheck disable=SC2013
    while IFS= read -r line; do
      case "$line" in
        *existing\ target\ is\ not\ owned\ by\ stow*|*existing\ target\ is\ neither*)
          _conflict=$(printf '%s\n' "$line" | sed -n 's/.*: //p')
          if [ -n "$_conflict" ] && [ -e "$_target/$_conflict" ]; then
            backup_path "$_target/$_conflict"
          fi
          ;;
        *cannot\ stow*|*over\ existing\ target*)
          _conflict=$(printf '%s\n' "$line" | sed -n 's/.*over existing target //p' | sed 's/ since.*//')
          if [ -n "$_conflict" ] && [ -e "$_target/$_conflict" ]; then
            backup_path "$_target/$_conflict"
          fi
          ;;
      esac
    done <"$_stow_err"
    stow -d "$DOTFILES_ROOT" -t "$_target" -R "$_pkg" || { rm -f "$_stow_err"; die "stow failed for $_pkg"; }
  }
  rm -f "$_stow_err"
}

install_dotfiles() {
  need_cmd git
  need_cmd stow

  if [ ! -d "$DOTFILES_ROOT/.git" ]; then
    die "DOTFILES_ROOT is not a git checkout: $DOTFILES_ROOT"
  fi

  if git -C "$DOTFILES_ROOT" status --porcelain | grep -q .; then
    warn "local uncommitted changes — skipping git pull"
  else
    log "pulling latest (ff-only)"
    git -C "$DOTFILES_ROOT" pull --ff-only || warn "git pull failed (continuing with local tree)"
  fi

  for _pkg in $STOW_PACKAGES; do
    # Pre-backup known conflict files for hypr/omarchy personal overlays.
    case "$_pkg" in
      hyprland)
        for _f in monitors.lua input.lua looknfeel.lua autostart.lua personal.lua bindings.lua; do
          _p="$HOME/.config/hypr/$_f"
          if [ -e "$_p" ] && [ ! -L "$_p" ]; then
            backup_path "$_p"
          fi
        done
        ensure_dir "$HOME/.config/hypr"
        ;;
      omarchy)
        if [ -e "$HOME/.config/omarchy/shell.json" ] && [ ! -L "$HOME/.config/omarchy/shell.json" ]; then
          backup_path "$HOME/.config/omarchy/shell.json"
        fi
        ensure_dir "$HOME/.config/omarchy/bar/scripts"
        ensure_dir "$HOME/.config/omarchy/extensions"
        if [ -e "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" ] \
          && [ ! -L "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" ]; then
          backup_path "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
        fi
        ensure_dir "$HOME/.config/omarchy/defaults"
        if [ -e "$HOME/.config/omarchy/defaults/agent" ] && [ ! -L "$HOME/.config/omarchy/defaults/agent" ]; then
          backup_path "$HOME/.config/omarchy/defaults/agent"
        fi
        for _f in cpu-status.sh ram-status.sh warp-status.sh warp-toggle.sh; do
          _p="$HOME/.config/omarchy/bar/scripts/$_f"
          if [ -e "$_p" ] && [ ! -L "$_p" ]; then
            backup_path "$_p"
          fi
        done
        ;;
      bash)
        ensure_dir "$HOME/.config/bash"
        for _f in rc aliases.sh functions.sh tmux-dev.sh progress.sh; do
          _p="$HOME/.config/bash/$_f"
          if [ -e "$_p" ] && [ ! -L "$_p" ]; then
            backup_path "$_p"
          fi
        done
        ;;
      mise)
        ensure_dir "$HOME/.config/mise"
        if [ -e "$HOME/.config/mise/config.toml" ] && [ ! -L "$HOME/.config/mise/config.toml" ]; then
          backup_path "$HOME/.config/mise/config.toml"
        fi
        ;;
      tmux)
        ensure_dir "$HOME/.config/tmux"
        if [ -e "$HOME/.config/tmux/tmux.conf" ] && [ ! -L "$HOME/.config/tmux/tmux.conf" ]; then
          backup_path "$HOME/.config/tmux/tmux.conf"
        fi
        ;;
      mpv)
        ensure_dir "$HOME/.config/mpv"
        if [ -e "$HOME/.config/mpv/mpv.conf" ] && [ ! -L "$HOME/.config/mpv/mpv.conf" ]; then
          backup_path "$HOME/.config/mpv/mpv.conf"
        fi
        ;;
      git-hooks)
        # A real ~/.git-hooks keeps stow from folding the dir into one symlink (git lfs install
        # writes into core.hooksPath); pre-existing plain hook files are backed up, then linked.
        ensure_dir "$HOME/.git-hooks"
        for _f in commit-msg post-checkout post-commit post-merge pre-push; do
          _p="$HOME/.git-hooks/$_f"
          if [ -e "$_p" ] && [ ! -L "$_p" ]; then
            backup_path "$_p"
          fi
        done
        ;;
      lazyvim)
        if [ -e "$HOME/.config/nvim" ] && [ ! -L "$HOME/.config/nvim" ]; then
          # Whole tree — only backup if not already a stow link root
          backup_path "$HOME/.config/nvim"
        fi
        ;;
    esac
    _stow_package "$_pkg"
  done
}
