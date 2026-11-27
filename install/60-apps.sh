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
  if command -v gcloud >/dev/null 2>&1 || _pkg_present google-cloud-cli; then
    log "gcloud present"
  else
    _aur_add google-cloud-cli
  fi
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

  log "apps module finished"
}
