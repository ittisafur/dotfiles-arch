# shellcheck shell=sh
# Phonetic Bengali via OpenBangla + fcitx5 (ki koro -> কি করো).
# XKB Probhat is a fixed keymap, not phonetic — removed from hypr input.lua.

install_bengali() {
  need_cmd omarchy

  if ! pacman -Q fcitx5 >/dev/null 2>&1; then
    omarchy pkg add fcitx5 fcitx5-gtk fcitx5-qt fcitx5-configtool || warn "fcitx5 install failed"
  else
    log "fcitx5 present"
  fi

  if pacman -Q fcitx5-openbangla-git >/dev/null 2>&1 ||
    pacman -Q openbangla-keyboard-git >/dev/null 2>&1 ||
    pacman -Q openbangla-keyboard >/dev/null 2>&1; then
    log "OpenBangla present"
  else
    log "installing OpenBangla (fcitx5)"
    # Prefer fcitx5-openbangla-git; falls back to openbangla-keyboard package set.
    if ! omarchy pkg aur add fcitx5-openbangla-git; then
      warn "fcitx5-openbangla-git failed; trying openbangla-keyboard"
      omarchy pkg aur add openbangla-keyboard || \
        warn "OpenBangla AUR install failed — install fcitx5-openbangla-git manually"
    fi
  fi

  # Session env for fcitx5 (Omarchy/Hyprland)
  _env="$HOME/.config/hypr/hyprland.lua"
  # Prefer user env file Omarchy documents — use ~/.config/environment.d
  ensure_dir "$HOME/.config/environment.d"
  _im="$HOME/.config/environment.d/fcitx5.conf"
  if [ ! -f "$_im" ]; then
    log "writing $_im"
    cat >"$_im" <<'EOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
EOF
  else
    log "fcitx5 environment.d present"
  fi

  # Autostart fcitx5 if not already launched by Omarchy
  _as="$HOME/.config/hypr/autostart.lua"
  if [ -f "$_as" ] && ! grep -Fq 'fcitx5' "$_as"; then
    log "adding fcitx5 to autostart.lua"
    printf '\no.launch_on_start("fcitx5 -d")\n' >>"$_as"
  fi

  log "Bengali: enable OpenBangla in fcitx5-configtool (Addons → OpenBangla)."
  log "Type phonetically after switching IM (usually Ctrl+Space)."
}
