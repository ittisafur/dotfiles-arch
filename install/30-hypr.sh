# shellcheck shell=sh
# Wire personal.lua into stock Omarchy hyprland.lua and validate.

HYPRLAND_LUA="${HOME}/.config/hypr/hyprland.lua"
PERSONAL_REQUIRE='require("hypr.personal")'

install_hypr() {
  ensure_dir "$HOME/.config/hypr"

  if [ ! -f "$HYPRLAND_LUA" ]; then
    die "missing $HYPRLAND_LUA — is Omarchy Hyprland installed?"
  fi

  if grep -Fq "$PERSONAL_REQUIRE" "$HYPRLAND_LUA"; then
    log "hypr.personal already required"
  else
    log "appending require(\"hypr.personal\") to hyprland.lua"
    {
      printf '\n'
      printf '%s\n' "-- Personal window rules from ~/dotfiles/hyprland (managed by install/30-hypr.sh)."
      printf '%s\n' "$PERSONAL_REQUIRE"
    } >>"$HYPRLAND_LUA"
  fi

  if command -v hyprctl >/dev/null 2>&1; then
    log "reloading Hyprland"
    hyprctl reload >/dev/null 2>&1 || warn "hyprctl reload failed"
    _errs=$(hyprctl configerrors 2>/dev/null || true)
    if [ -n "$_errs" ] && [ "$_errs" != "" ]; then
      # Empty or "no errors" style — print whatever hyprctl returns if non-empty meaningful
      case "$_errs" in
        *[Ee]rror*|*[Ff]ail*|*\[*)
          warn "hyprctl configerrors:"
          printf '%s\n' "$_errs" >&2
          ;;
        *)
          log "hyprctl configerrors: $_errs"
          ;;
      esac
    else
      log "hyprctl configerrors: clean"
    fi
  else
    warn "hyprctl not available (not in a Hyprland session?)"
  fi
}
