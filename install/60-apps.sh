# shellcheck shell=sh
# Desktop apps, CLIs, and web apps for day-to-day work.

_webapp() {
  # _webapp Name URL [icon]
  _name=$1
  _url=$2
  _icon=${3:-}
  need_cmd omarchy
  if [ -f "$HOME/.local/share/applications/${_name}.desktop" ] ||
    [ -f "/usr/share/omarchy/applications/${_name}.desktop" ] ||
    [ -f "/usr/share/applications/${_name}.desktop" ]; then
    log "webapp present: $_name"
    return 0
  fi
  log "webapp: $_name"
  if [ -n "$_icon" ]; then
    omarchy webapp install "$_name" "$_url" "$_icon" || warn "webapp failed: $_name"
  else
    omarchy webapp install "$_name" "$_url" "$_name" || warn "webapp failed: $_name"
  fi
}

_ensure_warp_service() {
  if ! command -v warp-cli >/dev/null 2>&1; then
    return 0
  fi
  if systemctl is-enabled warp-svc >/dev/null 2>&1; then
    log "warp-svc enabled"
  else
    log "enabling warp-svc"
    sudo systemctl enable --now warp-svc 2>/dev/null || \
      pkexec systemctl enable --now warp-svc 2>/dev/null || \
      warn "enable warp-svc manually: sudo systemctl enable --now warp-svc"
  fi
}

# Print the mpv hwdec value for the GPU vendor found under a sysfs root.
# _mpv_hwdec_for_gpu [sysroot]   (default /sys; tests pass a fake tree)
# Reads <root>/class/drm/card*/device/vendor and <root>/module/nvidia.
_mpv_hwdec_for_gpu() {
  _root=${1:-/sys}
  _hw=no
  for _v in "$_root"/class/drm/card*/device/vendor; do
    [ -r "$_v" ] || continue
    case "$(cat "$_v" 2>/dev/null)" in
      0x1002 | 0x8086) _hw=vaapi; break ;;
      0x10de)
        if [ -d "$_root/module/nvidia" ]; then _hw=nvdec; else _hw=vaapi; fi
        break ;;
    esac
  done
  printf '%s\n' "$_hw"
}

# Write ~/.config/mpv/gpu.conf (generated per machine, never stowed). Idempotent.
_mpv_gpu_conf() {
  _hw=$(_mpv_hwdec_for_gpu "${1:-/sys}")
  _dir=${MPV_CONF_DIR:-$HOME/.config/mpv}
  _f="$_dir/gpu.conf"
  ensure_dir "$_dir"
  _new=$(printf '%s\n' \
    '# Generated per machine by install/60-apps.sh from the GPU vendor; do not edit or commit.' \
    "hwdec=$_hw")
  if [ -f "$_f" ] && [ "$(cat "$_f")" = "$_new" ]; then
    log "mpv gpu.conf up to date (hwdec=$_hw)"
  else
    printf '%s\n' "$_new" >"$_f"
    log "mpv gpu.conf: hwdec=$_hw"
  fi
  case "$_hw" in
    vaapi) _repo_add libva-utils ;;
  esac
}

# --- Apps the host has that the base installer never installed (browser profiles come back with
# `bak adopt browsers`, the programs never did). Every list is a plain variable so the test can pin it. ---
# Browsers: google-chrome + brave-bin live in the Omarchy repo, firefox in extra.
APPS_BROWSER_PKGS="google-chrome brave-bin firefox"
# Editors / chat / media / notes: cursor-bin + spotify (Omarchy repo), the rest (extra).
APPS_DESKTOP_PKGS="cursor-bin signal-desktop obs-studio kdenlive xournalpp spotify"
# Voice dictation: voxtype-bin (Omarchy repo) types through wtype in Wayland (output.mode = "type").
APPS_VOXTYPE_PKGS="voxtype-bin wtype"
# Omarchy-repo packages (Packager: Omarchy on the reference host): grok-bot desktop agent, `owe` (provides the
# user unit owed.service), owe-lockfeed (lock-screen video feed plugin; does not depend on owe).
APPS_HOST_PKGS="grok-bot owe owe-lockfeed"

_apps_add_all() { # _apps_add_all "pkg pkg ..."  (repo packages; a failure of one never stops the rest)
  for _ap in $1; do
    _repo_add "$_ap"
  done
}

_apps_browsers() { _apps_add_all "$APPS_BROWSER_PKGS"; }
_apps_desktop() { _apps_add_all "$APPS_DESKTOP_PKGS"; }

# Enable and start a systemd user unit; idempotent, never fatal. An enabled but stopped unit is started again.
_user_unit_enable() {
  _uu=$1
  if ! systemctl --user show-environment >/dev/null 2>&1; then
    warn "no systemd user manager here: enable $_uu later with: systemctl --user enable --now $_uu"
    return 0
  fi
  if systemctl --user is-enabled --quiet "$_uu" 2>/dev/null; then
    if systemctl --user is-active --quiet "$_uu" 2>/dev/null; then
      log "present: $_uu enabled and active"
    else
      log "start (user): $_uu"
      systemctl --user start "$_uu" >/dev/null 2>&1 ||
        warn "$_uu is enabled but did not start (needs the graphical session): systemctl --user start $_uu"
    fi
    return 0
  fi
  log "enable --now (user): $_uu"
  systemctl --user enable --now "$_uu" >/dev/null 2>&1 && return 0
  # Starting needs the graphical session; enabling alone still wires it for the next login.
  systemctl --user enable "$_uu" >/dev/null 2>&1 &&
    { log "enabled $_uu (starts at next graphical login)"; return 0; }
  warn "could not enable $_uu: systemctl --user enable --now $_uu"
}

# Stow the voxtype package (hand-made user unit + config) WITHOUT folding: ~/.config/systemd and ~/.config/voxtype
# must stay real directories (`systemctl enable` and voxtype itself write next to these files). Absent package or
# missing stow: the packaged unit/config are used instead. Existing real files are backed up (or dropped when identical).
_voxtype_stow() {
  _vd="${DOTFILES_ROOT:-$HOME/dotfiles}/voxtype"
  if [ ! -d "$_vd" ]; then
    log "voxtype stow package absent: using the packaged unit and config"
    return 0
  fi
  if ! command -v stow >/dev/null 2>&1; then
    warn "stow missing: voxtype unit/config not linked"
    return 0
  fi
  ensure_dir "$HOME/.config/systemd/user"
  ensure_dir "$HOME/.config/voxtype"
  for _vf in .config/systemd/user/voxtype.service .config/voxtype/config.toml; do
    [ -f "$_vd/$_vf" ] || continue
    _vt="$HOME/$_vf"
    if [ -e "$_vt" ] && [ ! -L "$_vt" ]; then
      if cmp -s "$_vd/$_vf" "$_vt"; then rm -f "$_vt"; else backup_path "$_vt"; fi
    fi
  done
  log "stow voxtype -> $HOME"
  stow --no-folding -d "${DOTFILES_ROOT:-$HOME/dotfiles}" -t "$HOME" -R voxtype || warn "stow failed for voxtype"
}

# The whisper model the config asks for (default base.en); the daemon does not start without it.
_voxtype_model() {
  _vm=${VOXTYPE_MODEL:-}
  if [ -z "$_vm" ]; then
    _vm=$(sed -n 's/^model[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' "$HOME/.config/voxtype/config.toml" 2>/dev/null | head -n1)
  fi
  [ -n "$_vm" ] || _vm=base.en
  _vmf="${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models/ggml-$_vm.bin"
  if [ -s "$_vmf" ]; then
    log "present: voxtype model $_vm"
    return 0
  fi
  log "voxtype model: $_vm"
  voxtype setup --download --model "$_vm" --quiet --no-post-install || warn "voxtype model download failed: voxtype setup --download --model $_vm"
}

_apps_voxtype() {
  _apps_add_all "$APPS_VOXTYPE_PKGS"
  if ! command -v voxtype >/dev/null 2>&1; then
    warn "voxtype missing: skipping its unit and model"
    return 0
  fi
  _voxtype_stow
  _voxtype_model
  _user_unit_enable voxtype.service
}

# owed.service (from `owe`) is the OWE wallpaper-engine daemon that owe-lockfeed plugs into.
_apps_host_extras() {
  _apps_add_all "$APPS_HOST_PKGS"
  if _pkg_present owe; then
    _user_unit_enable owed.service
  else
    warn "owe missing: owed.service not enabled"
  fi
}

# The full google-cloud-cli (AUR, /opt/google-cloud-cli, what the reference host runs; the GKE auth plugin depends on
# it). A base image may ship google-cloud-cli-lite instead: it provides `gcloud` (so a `command -v gcloud` test would
# wrongly say "present") but conflicts with the full package and does not satisfy the plugin's dependency. Migrate it:
# remove -lite (only the package; ~/.config/gcloud is untouched), install the full one, and put -lite back if that
# fails so an existing gcloud is never lost. Idempotent; never fatal.
_gcloud_full_cli() {
  if _pkg_present google-cloud-cli; then
    log "present: google-cloud-cli"
    return 0
  fi
  if _pkg_present google-cloud-cli-lite; then
    log "migrating google-cloud-cli-lite -> google-cloud-cli"
    if ! { sudo pacman -Rdd --noconfirm google-cloud-cli-lite 2>/dev/null ||
      pkexec pacman -Rdd --noconfirm google-cloud-cli-lite 2>/dev/null; }; then
      warn "could not remove google-cloud-cli-lite (needed before the full package): sudo pacman -Rdd google-cloud-cli-lite; then re-run module apps"
      return 0
    fi
    _aur_add google-cloud-cli
    if ! _pkg_present google-cloud-cli; then
      warn "full google-cloud-cli failed; restoring google-cloud-cli-lite"
      omarchy pkg add google-cloud-cli-lite 2>/dev/null || omarchy pkg aur add google-cloud-cli-lite ||
        warn "could not restore google-cloud-cli-lite: omarchy pkg aur add google-cloud-cli-lite"
    fi
    return 0
  fi
  if command -v gcloud >/dev/null 2>&1; then
    log "gcloud present (not a pacman package): leaving it"
    return 0
  fi
  _aur_add google-cloud-cli
}

install_apps() {
  # --- Beekeeper ---
  if command -v beekeeper-studio >/dev/null 2>&1 || _pkg_present beekeeper-studio; then
    log "Beekeeper Studio present"
  else
    _aur_add beekeeper-studio
  fi

  # --- Cloudflare WARP (bar warp-* scripts) ---
  if command -v warp-cli >/dev/null 2>&1 || _pkg_present cloudflare-warp-bin; then
    log "Cloudflare WARP present"
  else
    _aur_add cloudflare-warp-bin
  fi
  _ensure_warp_service
  if command -v warp-cli >/dev/null 2>&1; then
    warp-cli --accept-tos registration show >/dev/null 2>&1 || \
      warp-cli --accept-tos registration new >/dev/null 2>&1 || \
      warn "warp registration: run: warp-cli --accept-tos registration new"
  fi

  # --- cloudflared (tunnels / Access CLI; no tunnel auto-created) ---
  if command -v cloudflared >/dev/null 2>&1 || _pkg_present cloudflared; then
    log "cloudflared present"
  else
    _repo_add cloudflared || _aur_add cloudflared
  fi

  # --- Mail ---
  if command -v mailspring >/dev/null 2>&1 || _pkg_present mailspring-bin || _pkg_present mailspring; then
    log "Mailspring present"
  else
    _aur_add mailspring-bin
  fi

  # --- Chat / collab native ---
  if _pkg_present slack-desktop; then
    log "present: slack-desktop"
  else
    _repo_add slack-desktop
    _pkg_present slack-desktop || _aur_add slack-desktop
  fi
  # Discord: Omarchy ships a webapp launcher; refresh apps to restore it
  if [ -f /usr/share/omarchy/applications/Discord.desktop ] ||
    [ -f "$HOME/.local/share/applications/Discord.desktop" ]; then
    log "Discord launcher present"
  else
    omarchy refresh applications >/dev/null 2>&1 || warn "omarchy refresh applications failed"
  fi

  # --- API client ---
  if command -v postman >/dev/null 2>&1 || _pkg_present postman-bin; then
    log "Postman present"
  else
    _aur_add postman-bin
  fi

  # Bengali fonts (phonetic IM is install/80-bengali.sh)
  _repo_add ttf-indic-otf
  _repo_add fcitx5-configtool

  # --- Cloud CLIs ---
  _repo_add aws-cli-v2
  _gcloud_full_cli
  if command -v mise >/dev/null 2>&1; then
    log "mise install (tools from ~/.config/mise/config.toml)"
    mise install || warn "mise install had errors"
  fi

  # --- mpv hardware decoding (per-GPU, see _mpv_gpu_conf) ---
  _mpv_gpu_conf

  # --- Web apps ---
  _webapp Trello https://trello.com discord
  _webapp Slack https://app.slack.com/client
  # Prefer native slack when installed; webapp is fine as fallback bookmark
  _webapp Discord https://discord.com/channels/@me omarchy-discord
  _webapp Postman https://web.postman.co

  # --- Browsers, desktop apps, voxtype, host extras (see the lists at the top of this file) ---
  _apps_browsers || warn "apps group failed: browsers"
  _apps_desktop || warn "apps group failed: desktop apps"
  _apps_voxtype || warn "apps group failed: voxtype"
  _apps_host_extras || warn "apps group failed: host extras"

  log "apps module finished"
}
