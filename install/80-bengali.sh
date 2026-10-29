# shellcheck shell=sh
# Phonetic Bengali via OpenBangla + fcitx5, with English toggle (im-toggle).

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
    if ! omarchy pkg aur add fcitx5-openbangla-git; then
      warn "fcitx5-openbangla-git failed; trying openbangla-keyboard"
      omarchy pkg aur add openbangla-keyboard || \
        warn "OpenBangla AUR install failed"
    fi
  fi

  ensure_dir "$HOME/.config/environment.d"
  _imenv="$HOME/.config/environment.d/fcitx5.conf"
  if [ ! -f "$_imenv" ]; then
    log "writing $_imenv"
    cat >"$_imenv" <<'EOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
EOF
  fi

  # Persist US + OpenBangla in the fcitx5 profile (survives restarts)
  ensure_dir "$HOME/.config/fcitx5"
  cat >"$HOME/.config/fcitx5/profile" <<'EOF'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=keyboard-us

[Groups/0/Items/0]
Name=keyboard-us

[Groups/0/Items/1]
Name=openbangla

[GroupOrder]
0=Default
EOF
  log "wrote fcitx5 profile (keyboard-us + openbangla)"

  cat >"$HOME/.config/fcitx5/config" <<'EOF'
[Hotkey]
EnumerateWithTriggerKeys=True
TriggerKeys=Control+space

[Behavior]
ActiveByDefault=False
ShareInputState=No
EOF

  _as="$HOME/.config/hypr/autostart.lua"
  if [ -f "$_as" ] && ! grep -Fq 'fcitx5' "$_as"; then
    log "adding fcitx5 to autostart.lua"
    printf '\no.launch_on_start("fcitx5 -d --disable=notificationitem")\n' >>"$_as"
  fi

  # Reload/start fcitx5 so profile applies now
  if command -v fcitx5-remote >/dev/null 2>&1; then
    pkill fcitx5 >/dev/null 2>&1 || true
    sleep 1
    fcitx5 -d --disable=notificationitem >/dev/null 2>&1 || true
    sleep 1
    fcitx5-remote -r >/dev/null 2>&1 || true
  fi

  if [ -x "$HOME/.local/bin/im-toggle" ]; then
    log "im-toggle ready — SUPER+SHIFT+I or: im-toggle / Ctrl+Space"
  else
    warn "im-toggle missing — re-stow bin package"
  fi

  log "Bangla: OpenBangla phonetic (ki koro → কি করো). Toggle: SUPER+SHIFT+I"
}
