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
    # rustc has SIGSEGV'd under parallel AUR load on the golden VM; keep cargo light.
    CARGO_BUILD_JOBS=1
    export CARGO_BUILD_JOBS
    _aur_add fcitx5-openbangla-git
    if ! pacman -Q fcitx5-openbangla-git >/dev/null 2>&1 &&
      ! pacman -Q openbangla-keyboard-git >/dev/null 2>&1; then
      warn "fcitx5-openbangla-git failed; trying openbangla-keyboard"
      _aur_add openbangla-keyboard
    fi
    unset CARGO_BUILD_JOBS
  fi

  # Wayland: do not set GTK_IM_MODULE (use text-input-v3). Keep QT/X11 vars.
  # https://fcitx-im.org/wiki/Using_Fcitx_5_on_Wayland
  ensure_dir "$HOME/.config/environment.d"
  _imenv="$HOME/.config/environment.d/fcitx5.conf"
  log "writing $_imenv (Wayland-safe IM env)"
  cat >"$_imenv" <<'EOF'
# Wayland: leave GTK_IM_MODULE unset so Gtk3/4 use text-input-v3
# (fcitx Wayland Diagnose warns if it is set). X11/Gtk2 apps still get
# fcitx via ~/.gtkrc-2.0. Keep QT_IM_MODULE for Hyprland/Qt5.
# https://fcitx-im.org/wiki/Using_Fcitx_5_on_Wayland
INPUT_METHOD=fcitx
QT_IM_MODULE=fcitx
QT_IM_MODULES=wayland;fcitx
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
EOF

  if [ ! -f "$HOME/.gtkrc-2.0" ] || ! grep -Fq 'gtk-im-module="fcitx"' "$HOME/.gtkrc-2.0" 2>/dev/null; then
    log "writing $HOME/.gtkrc-2.0 (Gtk2 → fcitx without GTK_IM_MODULE)"
    printf '%s\n' '# Gtk2 has no Wayland IM; force fcitx when GTK_IM_MODULE is unset globally.' \
      'gtk-im-module="fcitx"' >"$HOME/.gtkrc-2.0"
  fi

  # Stop a running fcitx5 BEFORE writing its profile: on exit it saves its in-memory (default) profile
  # and would overwrite what we write below (seen on a fresh desktop session).
  if pgrep -x fcitx5 >/dev/null 2>&1; then
    pkill -x fcitx5 >/dev/null 2>&1 || true
    sleep 2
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
  _fcitx_launch='o.launch_on_start("env -u GTK_IM_MODULE fcitx5 -d")'
  if [ -f "$_as" ]; then
    if grep -Fq 'env -u GTK_IM_MODULE fcitx5' "$_as" 2>/dev/null; then
      log "autostart.lua already Wayland-safe for fcitx5"
    elif grep -Fq 'fcitx5' "$_as" 2>/dev/null; then
      log "updating fcitx5 autostart to unset GTK_IM_MODULE"
      # shellcheck disable=SC2016
      sed -i 's/o\.launch_on_start(".*fcitx5[^"]*")/o.launch_on_start("env -u GTK_IM_MODULE fcitx5 -d")/' "$_as" \
        || printf '\n%s\n' "$_fcitx_launch" >>"$_as"
    else
      log "adding fcitx5 to autostart.lua"
      printf '\n%s\n' "$_fcitx_launch" >>"$_as"
    fi
  fi

  # Reload/start fcitx5 so profile applies now (no GTK_IM_MODULE on Wayland)
  if command -v fcitx5-remote >/dev/null 2>&1; then
    pkill fcitx5 >/dev/null 2>&1 || true
    sleep 1
    env -u GTK_IM_MODULE fcitx5 -d >/dev/null 2>&1 || true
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
