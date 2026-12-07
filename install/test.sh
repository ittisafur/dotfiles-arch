#!/bin/sh
# Smoke tests for the Omarchy bootstrap. Exit non-zero on failure.
# Usage: ./install/test.sh

set -eu

DOTFILES_ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/.." && pwd)}
fail=0

ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
warn() { printf 'warn- %s\n' "$*"; }

check_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    ok "cmd $1"
  else
    bad "cmd missing: $1"
  fi
}

check_link() {
  if [ -L "$1" ]; then
    ok "link $1"
  else
    bad "not a symlink: $1"
  fi
}

check_file() {
  if [ -f "$1" ]; then
    ok "file $1"
  else
    bad "missing file: $1"
  fi
}

printf 'DOTFILES_ROOT=%s\n' "$DOTFILES_ROOT"

# --- tier selection --------------------------------------------------------------------------
# TEST_TIER=1: only the "work-ready" (tier 1) checks. TEST_TIER=all: everything.
# Default: all, unless install tier 2 is still running in the background (then tier 1 only; the
# tier-2 run executes the full suite itself when it ends and reports in its notification).
TEST_TIER=${TEST_TIER:-}
if [ -z "$TEST_TIER" ]; then
  TEST_TIER=all
  _t2s="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tier2.status"
  if [ -r "$_t2s" ]; then
    _t2state=$(sed -n 's/^state=//p' "$_t2s")
    _t2unit=$(sed -n 's/^unit=//p' "$_t2s")
    case "$_t2state" in
      starting|running)
        if [ -n "$_t2unit" ] && systemctl --user is-active --quiet "$_t2unit" 2>/dev/null; then
          TEST_TIER=1
          warn "install tier 2 still running ($_t2unit): tier-1 checks only (full: TEST_TIER=all $0)"
        fi ;;
    esac
  fi
fi
printf 'TEST_TIER=%s\n' "$TEST_TIER"

# --- tier 1: work-ready ----------------------------------------------------------------------
_docker_ps() { docker ps --format '{{.Names}}' 2>/dev/null || sudo -n docker ps --format '{{.Names}}' 2>/dev/null; }
check_cmd stow
check_cmd git
check_link "$HOME/.config/bash/rc"
check_link "$HOME/.local/bin/token-set"
check_link "$HOME/.config/git/dotfiles.gitconfig"
# Effective identity (all scopes, outside any repo) must be the one from dotfiles.gitconfig.
_git_want=$(git config --file "$DOTFILES_ROOT/git/.config/git/dotfiles.gitconfig" --get user.email 2>/dev/null || true)
_git_have=$(cd / && git config --get user.email 2>/dev/null || true)
if [ -n "$_git_want" ] && [ "$_git_have" = "$_git_want" ] && [ -n "$(cd / && git config --get user.name 2>/dev/null)" ]; then
  ok "git identity: $(cd / && git config --get user.name) <$_git_have>"
else
  bad "git user.email is '${_git_have:-<unset>}', expected '${_git_want:-?}' (module git)"
fi
_git_home=$(git config --file "$HOME/.gitconfig" --get user.email 2>/dev/null || true)
if [ -n "$_git_home" ] && [ "$_git_home" != "$_git_want" ]; then
  warn "~/.gitconfig overrides user.email ($_git_home) over ~/.config/git (dotfiles: $_git_want)"
fi
_tab=$(printf '\t')
# tracked manifest + the private overlay's rows (client repos), as install/92-repos.sh reads them
for _rf in "$DOTFILES_ROOT/install/repos.tsv" "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/repos.tsv"; do
  [ -r "$_rf" ] || continue
  while IFS="$_tab" read -r _rp _ru _rc _rr; do
    case "$_rp" in ''|'#'*) continue ;; esac
    case "${_rc:-own}" in work|own) ;; *) continue ;; esac
    if [ -d "$HOME/$_rp/.git" ]; then ok "repo $_rp"; else bad "repo not cloned: $_rp (module repos)"; fi
  done <"$_rf"
done
for _t in node pnpm python uv go; do
  if command -v "$_t" >/dev/null 2>&1 || mise which "$_t" >/dev/null 2>&1; then ok "tool $_t"; else bad "tool missing: $_t (module mise-core)"; fi
done
if systemctl is-active docker >/dev/null 2>&1; then ok "docker active"; else bad "docker not active (module docker)"; fi
_running=$(_docker_ps || true)
for _c in postgres18 mysql97; do
  if printf '%s\n' "$_running" | grep -qx "$_c"; then ok "container $_c running"; else bad "container $_c not running (module ${_c%%[0-9]*})"; fi
done
for _f in "$DOTFILES_ROOT"/install/*.sh; do
  if sh -n "$_f" 2>/dev/null; then :; else bad "syntax error: install/${_f##*/}"; fi
done
ok "install/*.sh syntax checked"
if _lst=$(sh "$DOTFILES_ROOT/install/main.sh" --list 2>&1) && printf '%s\n' "$_lst" | grep -q '^tier 1 .*restore-work.*[ (]repos'; then
  ok "main.sh --list (tier 1: restore-work before repos)"
else
  bad "main.sh --list failed"
fi
if [ "$TEST_TIER" = 1 ]; then
  if [ "$fail" -ne 0 ]; then printf '\n%s\n' "tier-1 tests FAILED"; exit 1; fi
  printf '\n%s\n' "tier-1 tests passed"
  exit 0
fi

check_cmd stow
check_cmd bash
check_cmd git
check_cmd wget
check_cmd token-set
check_cmd token-list
check_cmd weather-unit-toggle
check_cmd minikube
check_cmd kubectl

check_link "$HOME/.config/hypr/monitors.lua"
check_link "$HOME/.config/hypr/input.lua"
check_link "$HOME/.config/hypr/personal.lua"
check_link "$HOME/.config/hypr/bindings.lua"
if grep -Fq 'Mailspring' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include Mailspring"
else
  bad "bindings.lua missing personal app shortcuts"
fi
check_link "$HOME/.config/omarchy/shell.json"
check_link "$HOME/.config/bash/rc"
check_link "$HOME/.local/bin/token-set"
if [ -x "$HOME/.local/bin/wslp" ]; then
  ok "cmd wslp (executable)"
elif command -v wslp >/dev/null 2>&1; then
  ok "cmd wslp"
else
  bad "cmd missing or not executable: wslp ($HOME/.local/bin/wslp)"
fi
if grep -Fq 'SUPER + ALT + V' "$HOME/.config/hypr/bindings.lua" 2>/dev/null \
  && grep -Fq 'wslp' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include wslp (SUPER+ALT+V)"
else
  bad "bindings.lua missing wslp / SUPER+ALT+V"
fi
_rc="$HOME/.config/nvim/lua/config/remote_clipboard.lua"
if [ -f "$_rc" ] && grep -Fq 'Never query' "$_rc" 2>/dev/null; then
  ok "remote_clipboard.lua (Never query OSC 52 read)"
else
  bad "remote_clipboard.lua missing or wrong paste policy"
fi
if [ -f "$_rc" ] && grep -Fq 'return osc52.paste' "$_rc" 2>/dev/null; then
  bad "remote_clipboard.lua uses osc52.paste (disallowed)"
else
  ok "remote_clipboard.lua no osc52.paste return"
fi

check_file "$HOME/.tokens/.github"
check_file "$HOME/.config/bash/exports.sh"

if grep -Fq 'require("hypr.personal")' "$HOME/.config/hypr/hyprland.lua"; then
  ok "hypr.personal required"
else
  bad "hypr.personal not in hyprland.lua"
fi

if grep -Fq 'dotfiles-arch bash' "$HOME/.bashrc"; then
  ok "bashrc sources personal layer"
else
  bad "bashrc missing personal bash marker"
fi

_shell=$(getent passwd "${USER:-$(id -un)}" | awk -F: '{print $7}')
case "$_shell" in
  */bash) ok "login shell bash ($_shell)" ;;
  *) bad "login shell is $_shell (want bash)" ;;
esac

if command -v hyprctl >/dev/null 2>&1; then
  _errs=$(hyprctl configerrors 2>/dev/null || true)
  if [ -z "$_errs" ]; then
    ok "hyprctl configerrors empty"
  else
    case "$_errs" in
      *[Ee]rror*) bad "hyprctl configerrors: $_errs" ;;
      *) ok "hyprctl configerrors: $_errs" ;;
    esac
  fi
else
  bad "hyprctl unavailable"
fi

# Desktop / cloud CLIs
for c in beekeeper-studio warp-cli mailspring aws postman slack; do
  if command -v "$c" >/dev/null 2>&1; then
    ok "cmd $c"
  else
    bad "cmd missing: $c"
  fi
done

[ -d /opt/google-cloud-cli/bin ] && PATH="/opt/google-cloud-cli/bin:$PATH"
if command -v gcloud >/dev/null 2>&1; then
  ok "cmd gcloud"
else
  bad "cmd missing: gcloud"
fi

for f in Trello.desktop Slack.desktop Postman.desktop; do
  if [ -f "$HOME/.local/share/applications/$f" ]; then
    ok "webapp $f"
  else
    bad "webapp missing: $f"
  fi
done

if pacman -Q fcitx5-openbangla-git >/dev/null 2>&1 || pacman -Q openbangla-keyboard-git >/dev/null 2>&1; then
  ok "OpenBangla package"
else
  bad "OpenBangla not installed"
fi

if [ -f "$HOME/.local/state/omarchy/settings/weather.json" ]; then
  ok "weather settings file"
else
  printf 'warn- weather.json not set yet (run weather-unit-toggle)\n'
fi

# Devtools / dirs / secrets layout
for c in docker foot lazygit lazydocker java rustc go; do
  if command -v "$c" >/dev/null 2>&1; then
    ok "cmd $c"
  else
    bad "cmd missing: $c"
  fi
done

if [ "$(omarchy-default-terminal 2>/dev/null || true)" = "foot" ] ||
  grep -q 'foot.desktop' "$HOME/.config/xdg-terminals.list" 2>/dev/null; then
  ok "default terminal foot"
else
  bad "default terminal is not foot"
fi

for d in Works Projects .tokens .config/bash; do
  if [ -d "$HOME/$d" ]; then
    ok "dir $HOME/$d"
  else
    bad "missing dir: $HOME/$d"
  fi
done

if [ -f "$HOME/.env" ]; then
  ok "file ~/.env (local secrets)"
else
  bad "missing ~/.env"
fi

if git -C "$DOTFILES_ROOT" check-ignore -q .env 2>/dev/null || \
  git -C "$DOTFILES_ROOT" check-ignore -q "$HOME/.env" 2>/dev/null || \
  grep -qE '^\.env$' "$DOTFILES_ROOT/.gitignore"; then
  ok ".env gitignored in repo"
else
  bad ".env not covered by gitignore"
fi

if systemctl is-active docker >/dev/null 2>&1; then
  ok "docker.service active"
else
  bad "docker.service not active"
fi

check_cmd im-toggle
if grep -Fq 'im-toggle' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include im-toggle"
else
  bad "bindings missing Bangla/English toggle"
fi

if grep -Fq 'openbangla' "$HOME/.config/fcitx5/profile" 2>/dev/null; then
  ok "fcitx5 profile has openbangla"
else
  bad "fcitx5 profile missing openbangla"
fi

if command -v hindsight-capture >/dev/null 2>&1; then
  ok "hindsight-capture on PATH"
else
  bad "hindsight-capture missing (stow bin)"
fi
if grep -q 'hindsight-capture' "$HOME/.claude/settings.json" 2>/dev/null; then
  ok "claude SessionEnd hook -> hindsight-capture"
else
  warn "claude SessionEnd hook for hindsight-capture not wired (run module: hindsight)"
fi
if grep -q 'claude-mem' "$HOME/.claude/settings.json" 2>/dev/null; then
  bad "claude-mem still referenced in ~/.claude/settings.json (retired; use hindsight)"
fi

if command -v psql >/dev/null 2>&1; then
  ok "cmd psql"
else
  bad "cmd missing: psql"
fi

_pg_ok=0
if docker ps --format '{{.Names}}' 2>/dev/null | grep -qx postgres18; then
  _pg_ok=1
elif command -v sudo >/dev/null 2>&1 && \
  sudo -n docker ps --format '{{.Names}}' 2>/dev/null | grep -qx postgres18; then
  _pg_ok=1
elif command -v pg_isready >/dev/null 2>&1 && \
  pg_isready -h 127.0.0.1 -p 5432 -U postgres >/dev/null 2>&1; then
  _pg_ok=1
fi
if [ "$_pg_ok" -eq 1 ]; then
  ok "postgres18 running (docker or pg_isready)"
else
  bad "postgres18 not reachable (docker ps / pg_isready)"
fi
_pg_ver=""
if [ -f "$HOME/.env" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$HOME/.env"
  set +a
fi
if command -v psql >/dev/null 2>&1; then
  _pg_ver=$(PGPASSWORD="${POSTGRES_PASSWORD:-password}" psql -h 127.0.0.1 -U "${POSTGRES_USER:-undefined}" -d postgres -Atc 'SHOW server_version;' 2>/dev/null || true)
fi
case "$_pg_ver" in
  18.*) ok "postgres server_version $_pg_ver (major 18)" ;;
  "") warn "could not read postgres server_version" ;;
  *) bad "postgres expected major 18, got: $_pg_ver" ;;
esac

# Agents: CLI default = cursor-agent; GUI = Hermes
if command -v hermes >/dev/null 2>&1 || [ -x "$HOME/.local/bin/hermes" ]; then
  ok "cmd hermes (GUI)"
else
  bad "cmd missing: hermes"
fi
if pacman -Q hermes-desktop >/dev/null 2>&1 || command -v hermes-desktop >/dev/null 2>&1; then
  ok "hermes-desktop (GUI)"
else
  bad "hermes-desktop missing"
fi
if command -v cursor-agent >/dev/null 2>&1 || [ -x "$HOME/.local/bin/cursor-agent" ]; then
  ok "cmd cursor-agent (CLI)"
else
  bad "cmd missing: cursor-agent"
fi
if [ -x "$HOME/.local/bin/cursor-agent-clipboard-patch" ]; then
  ok "cmd cursor-agent-clipboard-patch (executable)"
elif command -v cursor-agent-clipboard-patch >/dev/null 2>&1; then
  ok "cmd cursor-agent-clipboard-patch"
else
  bad "cmd missing or not executable: cursor-agent-clipboard-patch"
fi
if [ -x "$HOME/.local/bin/agent-wayland" ]; then
  ok "cmd agent-wayland (executable)"
else
  bad "cmd missing or not executable: agent-wayland"
fi
if command -v cursor-agent >/dev/null 2>&1 || [ -x "$HOME/.local/bin/cursor-agent" ] || [ -x "$HOME/.local/bin/agent" ]; then
  if _patch_out=$(cursor-agent-clipboard-patch 2>&1); then
    ok "cursor-agent clipboard patch: $_patch_out"
  else
    bad "cursor-agent-clipboard-patch failed: $_patch_out"
  fi
else
  warn "cursor-agent missing — skip clipboard patch check"
fi
if [ -f "$HOME/.config/omarchy/defaults/agent" ] && grep -qx cursor-agent "$HOME/.config/omarchy/defaults/agent"; then
  ok "default agent cursor-agent"
else
  bad "default agent not cursor-agent (got: $(cat "$HOME/.config/omarchy/defaults/agent" 2>/dev/null || echo none))"
fi
if grep -Fq 'Hermes' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include Hermes"
else
  bad "bindings missing Hermes"
fi

# SUPER+/ must not scale monitors (Omarchy default was easy to fat-finger)
if grep -Fq 'unbind("SUPER + SLASH")' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "SUPER+/ unbound from monitor scale"
else
  bad "SUPER+/ still bound to scale (missing unbind)"
fi
if command -v hyprctl >/dev/null 2>&1; then
  if hyprctl binds -j 2>/dev/null | grep -qE '"key"[[:space:]]*:[[:space:]]*"slash".*"omarchy-hyprland-monitor-scaling|"dispatcher".*scaling.*"key".*"slash"'; then
    bad "live hypr binds still map slash to monitor scaling"
  else
    ok "live hypr: slash not mapped to scaling"
  fi
fi

# Claude plugins/skill packs need `claude` to be logged in (done by hand after install, like the other cloud logins):
# when it is not, the two checks below warn instead of failing.
_claude_logged_in() { command -v claude >/dev/null 2>&1 && claude auth status 2>/dev/null | grep -q '"loggedIn": true'; }

# Claude plugins (at least a couple from the official set)
_plugin_count=0
if command -v claude >/dev/null 2>&1; then
  _plugin_count=$(claude plugin list 2>/dev/null | grep -cE 'commit-commands|feature-dev|code-review' || true)
fi
if [ "${_plugin_count:-0}" -ge 1 ]; then
  ok "claude plugins installed ($_plugin_count matched)"
elif ! _claude_logged_in; then
  printf 'warn- claude plugins not installed: claude is not logged in (log in, then re-run install/88-claude-skills.sh / 87-claude-plugins.sh)\n'
else
  bad "expected Claude plugins (commit-commands/feature-dev/…)"
fi

# Anthropic skill packs (88-claude-skills.sh)
_skill_count=0
if command -v claude >/dev/null 2>&1; then
  _skill_count=$(claude plugin list 2>/dev/null | grep -cE 'document-skills|example-skills|claude-api' || true)
fi
if [ "${_skill_count:-0}" -ge 1 ]; then
  ok "claude skill packs installed ($_skill_count matched)"
elif ! _claude_logged_in; then
  printf 'warn- claude skill packs not installed: claude is not logged in (log in, then re-run install/88-claude-skills.sh)\n'
else
  bad "expected Anthropic skill packs (document-skills/example-skills/…)"
fi

# Cross-linked Omarchy skills
if [ -L "$HOME/.claude/skills/omarchy" ] || [ -d "$HOME/.claude/skills/omarchy" ]; then
  ok "claude skill: omarchy"
else
  bad "missing ~/.claude/skills/omarchy"
fi
if [ -L "$HOME/.hermes/skills/omarchy" ] || [ -d "$HOME/.hermes/skills/omarchy" ]; then
  ok "hermes skill: omarchy"
else
  bad "missing ~/.hermes/skills/omarchy"
fi

# Hermes config prefs applied
if [ -f "$HOME/.hermes/config.yaml" ] && [ -f "$DOTFILES_ROOT/hermes/preferences.yaml" ]; then
  ok "hermes preferences file in repo"
else
  bad "missing hermes/preferences.yaml or ~/.hermes/config.yaml"
fi
if [ -f "$HOME/.hermes/omarchy-bootstrap.json" ]; then
  ok "hermes bootstrap marker"
else
  bad "missing ~/.hermes/omarchy-bootstrap.json"
fi

# Freelance trackers + password managers
if [ -x "$HOME/.local/bin/upwork" ]; then
  ok "upwork wrapper stowed"
else
  bad "upwork wrapper missing"
fi
if pacman -Q electron36-bin >/dev/null 2>&1; then
  ok "electron36-bin (prebuilt) installed"
elif pacman -Q electron36 >/dev/null 2>&1; then
  printf 'warn- electron36 source package present (prefer electron36-bin)\n'
else
  bad "electron36-bin missing (Upwork needs it)"
fi
if pacman -Q upwork >/dev/null 2>&1 && pacman -Q upwork-wayland >/dev/null 2>&1; then
  ok "AUR upwork + upwork-wayland installed"
elif pgrep -af 'yay -S.*upwork|makepkg.*electron36' >/dev/null 2>&1; then
  printf 'warn- AUR upwork still building (electron36)\n'
else
  bad "upwork AUR packages missing (run: omarchy pkg aur add upwork upwork-wayland)"
fi
if pacman -Q toptracker >/dev/null 2>&1 || [ -x /opt/toptracker/bin/TopTracker ]; then
  ok "toptracker AUR binary present"
elif pgrep -af 'yay -S.*toptracker|makepkg.*toptracker' >/dev/null 2>&1; then
  printf 'warn- AUR toptracker still building\n'
else
  bad "toptracker missing (run: omarchy pkg aur add toptracker)"
fi
if [ -f "$HOME/.config/environment.d/fcitx5.conf" ] && \
  ! grep -q '^GTK_IM_MODULE=' "$HOME/.config/environment.d/fcitx5.conf" 2>/dev/null; then
  ok "fcitx5 env is Wayland-safe (no GTK_IM_MODULE)"
elif [ -f "$HOME/.config/environment.d/fcitx5.conf" ]; then
  bad "fcitx5.conf still sets GTK_IM_MODULE (unset for Wayland)"
fi
if grep -Fq 'GDK_SCALE' "$HOME/.config/hypr/monitors.lua" 2>/dev/null; then
  ok "monitors.lua sets GDK_SCALE"
else
  bad "monitors.lua missing GDK_SCALE override"
fi
if grep -Fq 'dotfiles/private/aliases.sh' "$HOME/.config/bash/rc" 2>/dev/null; then
  ok "bash rc sources the private overlay's aliases.sh"
else
  bad "bash rc does not source the private overlay's aliases.sh"
fi
# Private overlay (client repos/aliases/gcloud accounts): optional, but never readable by others when present.
_pv="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private"
if [ -d "$_pv" ] && [ ! -L "$_pv" ]; then
  if [ "$(stat -c %a "$_pv")" = 700 ] && [ -z "$(find "$_pv" -perm /077 -print -quit 2>/dev/null)" ]; then
    ok "private overlay present, owner-only (700, nothing group/other-accessible)"
  else
    bad "private overlay $_pv is accessible to group/other (chmod -R go= $_pv)"
  fi
else
  warn "no private overlay ($_pv): client repos, aliases and gcloud accounts are not configured"
fi
if [ -r "$HOME/.local/share/blesh/ble.sh" ]; then
  ok "ble.sh autosuggest installed"
else
  bad "ble.sh missing"
fi
# Regression: live ble-attach must not redirect stderr (silences every later command).
# Ignore comments — the fix docs mention `ble-attach 2>/dev/null` as the anti-pattern.
# Use `grep --` so patterns starting with -- are not treated as options.
_rc_bash="$DOTFILES_ROOT/bash/.config/bash/rc"
if [ -f "$_rc_bash" ] &&
  grep -E -- '^[^#]*ble-attach[[:space:]]+2>' "$_rc_bash" >/dev/null 2>&1; then
  bad "bash rc redirects ble-attach stderr (silences command output)"
elif [ -f "$_rc_bash" ] && grep -Fq -- '--attach=none' "$_rc_bash" &&
  grep -E -- '^[^#]*ble-attach([[:space:]]|$)' "$_rc_bash" >/dev/null 2>&1; then
  ok "bash rc: ble --attach=none + plain ble-attach"
else
  bad "bash rc missing --attach=none / ble-attach pattern"
fi
if [ -f "$HOME/.blerc" ] && grep -Fq 'internal_suppress_bash_output' "$HOME/.blerc"; then
  ok "~/.blerc clears internal_suppress_bash_output"
else
  warn "~/.blerc missing suppress clear (optional)"
fi
if [ -f "$DOTFILES_ROOT/bash/.config/bash/progress.sh" ]; then
  ok "progress.sh present"
else
  bad "progress.sh missing"
fi
# Tailscale
if command -v tailscale >/dev/null 2>&1; then
  ok "cmd tailscale"
else
  bad "cmd missing: tailscale"
fi
if systemctl is-active --quiet tailscaled.service 2>/dev/null; then
  ok "tailscaled active"
else
  bad "tailscaled not active"
fi
if command -v tailscale >/dev/null 2>&1 &&
  tailscale debug prefs 2>/dev/null | grep -Fq "\"OperatorUser\": \"$USER\""; then
  ok "tailscale operator=$USER"
else
  bad "tailscale operator is not $USER"
fi
if command -v tailscale >/dev/null 2>&1; then
  _ts_state=$(tailscale status --json 2>/dev/null | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)
  case "$_ts_state" in
    Running|Starting) ok "tailscale BackendState=$_ts_state" ;;
    NeedsLogin|"") warn "tailscale logged out — run: tailscale up --accept-routes" ;;
    *) warn "tailscale BackendState=${_ts_state:-unknown}" ;;
  esac
fi
# remote-wsl client (SSH key + marked config block; no live SSH)
if [ -f "$HOME/.ssh/id_ed25519" ] && [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
  ok "ssh ed25519 keypair"
else
  bad "missing ~/.ssh/id_ed25519(.pub) — run remote-wsl module"
fi
if [ -f "$HOME/.ssh/config" ] &&
  grep -Fq '# BEGIN remote-wsl (dotfiles)' "$HOME/.ssh/config" &&
  grep -Fq '# END remote-wsl (dotfiles)' "$HOME/.ssh/config" &&
  grep -Eq '^Host[[:space:]].*\bwsl\b' "$HOME/.ssh/config"; then
  ok "ssh config remote-wsl block"
else
  bad "missing ~/.ssh/config remote-wsl block — run remote-wsl module"
fi
if [ -f "$DOTFILES_ROOT/install/wsl/bootstrap.sh" ]; then
  ok "install/wsl/bootstrap.sh present"
else
  bad "missing install/wsl/bootstrap.sh"
fi
if docker ps --format '{{.Names}}' 2>/dev/null | grep -qx mysql97 || \
  sudo -n docker ps --format '{{.Names}}' 2>/dev/null | grep -qx mysql97 || \
  (command -v ss >/dev/null 2>&1 && ss -ltn | grep -q ':3306'); then
  ok "mysql97 running"
else
  bad "mysql97 not reachable"
fi
if command -v mysql >/dev/null 2>&1 && mysql --version 2>&1 | grep -qi mariadb; then
  bad "mysql client is MariaDB — install percona-server-clients instead"
elif command -v mysql >/dev/null 2>&1; then
  ok "mysql client is not MariaDB ($(mysql --version 2>/dev/null | head -n1))"
else
  bad "mysql client missing"
fi
_mysql_ver=""
if command -v mysql >/dev/null 2>&1; then
  export PATH="${HOME}/.local/bin:${PATH}"
  _mysql_ver=$(mysql -h 127.0.0.1 -P 3306 -u "${MYSQL_USER:-undefined}" -p"${MYSQL_PASSWORD:-password}" -N -e "SELECT VERSION();" 2>/dev/null | head -n1 || true)
fi
case "$_mysql_ver" in
  9.7.*) ok "mysql VERSION() $_mysql_ver" ;;
  "") warn "could not read mysql VERSION()" ;;
  *) bad "mysql expected 9.7.x, got: $_mysql_ver" ;;
esac
if [ -f "$HOME/.my.cnf" ] && grep -q 'host=127.0.0.1' "$HOME/.my.cnf"; then
  ok "~/.my.cnf uses TCP 127.0.0.1"
else
  bad "~/.my.cnf missing TCP host (bare mysql would hit local socket)"
fi
# Postgres MySQL-style client defaults (TCP via PGHOST + ~/.pgpass)
if [ -f "$HOME/.pgpass" ]; then
  _pgpass_mode=$(stat -c '%a' "$HOME/.pgpass" 2>/dev/null || stat -f '%OLp' "$HOME/.pgpass" 2>/dev/null || echo '')
  case "$_pgpass_mode" in
    600|0600) ok "~/.pgpass mode 600" ;;
    *) bad "~/.pgpass mode is ${_pgpass_mode:-unknown} (want 600)" ;;
  esac
else
  bad "~/.pgpass missing"
fi
if [ -f "$HOME/.config/environment.d/postgres-docker.conf" ] &&
  grep -q '^PGHOST=127.0.0.1' "$HOME/.config/environment.d/postgres-docker.conf"; then
  ok "environment.d postgres-docker.conf PGHOST=127.0.0.1"
else
  bad "missing environment.d/postgres-docker.conf with PGHOST=127.0.0.1"
fi
if [ -f "$DOTFILES_ROOT/bash/.config/bash/db-clients.sh" ]; then
  ok "db-clients.sh present"
else
  bad "db-clients.sh missing"
fi
if command -v psql >/dev/null 2>&1; then
  if env -u PGPASSWORD PGHOST=127.0.0.1 PGPORT=5432 \
    psql -U "${POSTGRES_USER:-undefined}" -d "${POSTGRES_DB:-postgres}" \
    -c 'SELECT 1' >/dev/null 2>&1; then
    ok "psql -U via PGHOST + .pgpass (no -h / no PGPASSWORD)"
  else
    bad "psql -U failed with PGHOST + .pgpass"
  fi
fi
if [ -x "$DOTFILES_ROOT/devtools/db-smoke.sh" ]; then
  if "$DOTFILES_ROOT/devtools/db-smoke.sh" >/tmp/db-smoke.out 2>&1; then
    ok "db-smoke (MySQL + Postgres TCP CRUD)"
  else
    bad "db-smoke failed — see /tmp/db-smoke.out"
    sed -n '1,40p' /tmp/db-smoke.out 2>/dev/null | sed 's/^/  /' || true
  fi
else
  bad "missing executable $DOTFILES_ROOT/devtools/db-smoke.sh"
fi
if [ -x "$HOME/.local/bin/gcp/gcloud-use.sh" ]; then
  ok "gcp-scripts stowed (gcloud-use.sh)"
else
  bad "missing ~/.local/bin/gcp/gcloud-use.sh (stow gcp-scripts)"
fi
if grep -Fq 'CLOUDSDK_CORE_CHECK_GCE_METADATA=false' "$HOME/.config/bash/rc" 2>/dev/null; then
  ok "bash rc disables gcloud GCE metadata probe"
else
  bad "bash rc missing CLOUDSDK_CORE_CHECK_GCE_METADATA=false"
fi
if grep -Fq 'CLOUDSDK_CORE_CHECK_GCE_METADATA=false' "$HOME/.local/bin/gcp/gcloud-use.sh" 2>/dev/null \
  && ! grep -Fq 'print-access-token >/dev/null 2>&1' "$HOME/.local/bin/gcp/gcloud-use.sh" 2>/dev/null; then
  ok "gcloud-use.sh: metadata env + visible auth stderr"
else
  bad "gcloud-use.sh missing metadata env or still hides auth stderr (2>&1)"
fi
if grep -Fq 'check_gce_metadata false' "$DOTFILES_ROOT/install/67-gcloud.sh" 2>/dev/null; then
  ok "install/67-gcloud.sh sets check_gce_metadata false"
else
  bad "install/67-gcloud.sh missing check_gce_metadata false"
fi
if [ -x "$HOME/.local/share/nvim/molten-venv/bin/jupyter" ] || [ -x "$HOME/.local/bin/jupyter" ]; then
  ok "jupyter (molten-venv / ~/.local/bin)"
else
  bad "jupyter missing — run jupyter install module"
fi
if [ -x "$HOME/.local/share/nvim/molten-venv/bin/pip" ] || [ -x "$HOME/.local/share/nvim/molten-venv/bin/python" ]; then
  ok "molten-venv pip/python for jupytext.nvim build"
else
  bad "molten-venv missing pip/python"
fi
if [ -d "$HOME/.local/share/nvim/lazy/lazy.nvim" ] || [ -d "$HOME/.local/share/nvim/lazy/LazyVim" ]; then
  ok "nvim lazy plugin tree (headless sync)"
else
  bad "nvim lazy plugin tree missing — run nvim install module"
fi
# --- nvim notebooks + markdown (functional, headless) ---
_nvd="$HOME/.local/share/nvim"
if grep -Fq "molten-nvim" "$_nvd/rplugin.vim" 2>/dev/null; then
  ok "nvim: molten registered in rplugin.vim"
else
  bad "nvim: molten NOT registered (run :UpdateRemotePlugins / install nvim module)"
fi
if grep -Fq 'lang.markdown' "$DOTFILES_ROOT/lazyvim/.config/nvim/lazyvim.json" 2>/dev/null; then
  ok "nvim: markdown extra enabled"
else
  bad "nvim: lazyvim.json missing lang.markdown extra"
fi
for _p in python markdown markdown_inline latex bash lua json yaml; do
  if [ -f "$_nvd/site/parser/$_p.so" ]; then ok "nvim parser $_p"; else bad "nvim parser missing: $_p"; fi
done
if command -v nvim >/dev/null 2>&1 && [ -f "$_nvd/rplugin.vim" ]; then
  _nvout="$(timeout 60 nvim --headless \
    -c 'lua vim.defer_fn(function() local f={}; f[#f+1]="molten="..vim.fn.exists(":MoltenInit"); f[#f+1]="render="..tostring(pcall(require,"render-markdown")); f[#f+1]="mime="..tostring(pcall(require,"mimetypes")); io.stdout:write(table.concat(f," ").."\n"); vim.cmd("qa!") end, 4000)' 2>&1 || true)"
  case "$_nvout" in *"molten=2"*) ok "nvim headless: :MoltenInit exists" ;; *) bad "nvim headless: :MoltenInit missing ($_nvout)" ;; esac
  case "$_nvout" in *"render=true"*) ok "nvim headless: render-markdown loads" ;; *) bad "nvim headless: render-markdown missing" ;; esac
fi
if "$_nvd/molten-venv/bin/jupyter" kernelspec list 2>/dev/null | grep -q python3; then
  ok "jupyter kernelspec python3 registered"
else
  bad "jupyter kernelspec python3 missing"
fi
if [ -f "$HOME/.ipython/profile_default/startup/10-nvim-markdown.py" ]; then
  ok "ipython startup: Markdown output for nvim"
else
  bad "ipython startup 10-nvim-markdown.py missing (run jupyter install module)"
fi
for _c in magick tree-sitter luarocks; do
  if command -v "$_c" >/dev/null 2>&1; then ok "nvim dep $_c"; else bad "nvim dep missing: $_c"; fi
done
if command -v bw >/dev/null 2>&1; then
  ok "cmd bw"
else
  bad "cmd missing: bw"
fi
if command -v op >/dev/null 2>&1; then
  ok "cmd op"
else
  bad "cmd missing: op"
fi
if pacman -Q bitwarden >/dev/null 2>&1; then
  ok "pkg bitwarden"
else
  bad "pkg bitwarden missing"
fi
if pacman -Q 1password >/dev/null 2>&1; then
  ok "pkg 1password"
else
  bad "pkg 1password missing"
fi
if grep -Fq 'Upwork' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include Upwork"
else
  bad "bindings missing Upwork"
fi
if grep -Fq 'Bitwarden' "$HOME/.config/hypr/bindings.lua" 2>/dev/null; then
  ok "bindings include Bitwarden"
else
  bad "bindings missing Bitwarden"
fi

# first-backup: registered late in tier 2 (after project-deps), helper exists, local-only (no push / network)
if grep -Eq '^TIER2_MODULES=.*project-deps first-backup' "$DOTFILES_ROOT/install/main.sh" \
  && grep -q '^install_first_backup()' "$DOTFILES_ROOT/install/96-restore.sh"; then
  ok "first-backup registered after project-deps (tier 2)"
else
  bad "first-backup missing from TIER2_MODULES or install_first_backup not defined"
fi
if sed -n '/^install_first_backup()/,/^}/p' "$DOTFILES_ROOT/install/96-restore.sh" | grep -Eq 'bak[" ]+push|\$_bak" push|curl|wget|restic_repository'; then
  bad "install_first_backup must stay local (no push / network)"
else
  ok "install_first_backup is local-only"
fi

# project-deps: pnpm engine pin + one-line failure reasons (helpers run against fake project dirs and a fake pnpm)
_pdt=$(mktemp -d)
sed -n '/^_pd_last()/,/^}/p;/^_pd_reason()/,/^}/p;/^_pd_pnpm_pin()/,/^}/p' "$DOTFILES_ROOT/install/97-project-deps.sh" >"$_pdt/h.sh"
mkdir -p "$_pdt/bin" "$_pdt/p1" "$_pdt/p2"
printf '#!/bin/sh\necho 12.23.0\n' >"$_pdt/bin/pnpm"; chmod +x "$_pdt/bin/pnpm"
printf '{\n  "engines": {\n    "pnpm": "^9 || ^10 || ^11"\n  }\n}\n' >"$_pdt/p1/package.json"
printf '{\n  "engines": {\n    "pnpm": ">=9"\n  }\n}\n' >"$_pdt/p2/package.json"
printf '==== t: pnpm install\nERR_PNPM_OUTDATED_LOCKFILE x\n' >"$_pdt/l1"
_p1=$(PATH="$_pdt/bin:$PATH" sh -c '. "$1"; _pd_pnpm_pin "$2"' _ "$_pdt/h.sh" "$_pdt/p1")
_p2=$(PATH="$_pdt/bin:$PATH" sh -c '. "$1"; _pd_pnpm_pin "$2"' _ "$_pdt/h.sh" "$_pdt/p2")
_r1=$(sh -c '. "$1"; _pd_reason "$2"' _ "$_pdt/h.sh" "$_pdt/l1")
if [ "$_p1" = "pnpm@11" ] && [ -z "$_p2" ]; then ok "project-deps: pnpm pinned only when engines.pnpm excludes the installed major"; else bad "project-deps pnpm pin (got '$_p1' / '$_p2')"; fi
case "$_r1" in *"lockfile out of date"*) ok "project-deps: stale lockfile gets a readable reason" ;; *) bad "project-deps reason (got '$_r1')" ;; esac
rm -rf "$_pdt"

# bootstrap: escalating retry lines and 3 passphrase tries inside the 60 s window
if grep -q '^nag_otp()' "$DOTFILES_ROOT/install/bootstrap.sh" && grep -q '^nag_pass()' "$DOTFILES_ROOT/install/bootstrap.sh" \
  && sed -n '/^decrypt_bundle()/,/^}/p' "$DOTFILES_ROOT/install/bootstrap.sh" | grep -q '_pa" -ge 3'; then
  ok "bootstrap: OTP/passphrase retry lines and 3 passphrase tries"
else
  bad "bootstrap: retry lines or the 3-try passphrase loop missing"
fi
_dd=$(mktemp -d)
sed -n '/^decrypt_bundle()/,/^}/p' "$DOTFILES_ROOT/install/bootstrap.sh" >"$_dd/a"
sed -n '/^decrypt_bundle()/,/^}/p' "$DOTFILES_ROOT/bin/.local/bin/secrets-import" >"$_dd/b"
if [ -s "$_dd/a" ] && cmp -s "$_dd/a" "$_dd/b"; then
  ok "decrypt_bundle identical in bootstrap.sh and secrets-import"
else
  bad "decrypt_bundle drifted between bootstrap.sh and secrets-import"
fi
rm -rf "$_dd"

# first-run notices: dismissed only when resolved, wired into the end of tier 2
if grep -q '^dismiss_resolved_first_run_notices()' "$DOTFILES_ROOT/install/lib.sh" && grep -q '^  dismiss_resolved_first_run_notices' "$DOTFILES_ROOT/install/main.sh"; then
  ok "first-run notices: helper defined and called from finish_tier2"
else
  bad "first-run notices helper missing or not called"
fi

# --- one-click / backup / VM rig (presence + syntax; behaviour is covered by install/vm) ---
for _f in bin/.local/bin/secrets-export bin/.local/bin/secrets-import bin/.local/bin/bak bin/.local/bin/bak-sh bin/.local/bin/boot-publish bin/.local/bin/boot-otp-unlock bin/.local/bin/boot-otp-setup bin/.local/bin/sync-shutdown \
  install/bootstrap.sh install/main.sh install/25-git.sh install/55-workdev.sh install/96-restore.sh install/97-project-deps.sh install/66-jupyter.sh install/ipython-nvim-markdown.py install/68-nvim.sh install/92-repos.sh install/93-backup.sh install/94-virt.sh install/95-boot-agent.sh \
  install/vm/run.sh install/vm/test-run.sh; do
  if [ -f "$DOTFILES_ROOT/$_f" ]; then
    if case "$_f" in *.py) python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$DOTFILES_ROOT/$_f" 2>/dev/null ;; *) sh -n "$DOTFILES_ROOT/$_f" 2>/dev/null ;; esac; then ok "script $_f (syntax)"; else bad "syntax error: $_f"; fi
  else
    bad "missing: $_f"
  fi
done
if python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$DOTFILES_ROOT/bin/.local/bin/hindsight-capture" 2>/dev/null \
  && sh -n "$DOTFILES_ROOT/install/85-hindsight.sh" 2>/dev/null; then
  ok "hindsight-capture + 85-hindsight.sh (syntax)"
else
  bad "syntax error: hindsight-capture or install/85-hindsight.sh"
fi
if [ -f "$DOTFILES_ROOT/restic/.config/backup/excludes.txt" ] && \
  grep -Fq 'node_modules' "$DOTFILES_ROOT/restic/.config/backup/excludes.txt"; then
  ok "backup excludes include node_modules"
else
  bad "restic excludes missing or incomplete"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  if systemd-analyze --user verify "$DOTFILES_ROOT"/systemd/.config/systemd/user/bak-*.service \
    "$DOTFILES_ROOT"/systemd/.config/systemd/user/bak-*.timer >/dev/null 2>&1; then
    ok "bak systemd units verify"
  else
    warn "bak systemd units did not verify (check systemd-analyze --user verify)"
  fi
fi
if [ -f "$DOTFILES_ROOT/systemd/.config/systemd/user/bak-shutdown-push.service" ] && \
  grep -Fq 'shutdown-push' "$DOTFILES_ROOT/systemd/.config/systemd/user/bak-shutdown-push.service"; then
  ok "bak-shutdown-push.service present"
else
  bad "bak-shutdown-push.service missing"
fi
if grep -Eq '"\$BAK" changed|\$BAK changed' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown" && \
  grep -Fq 'BAK_PUSH_DEFER_BYTES' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown" && \
  grep -Fq 'pending-bytes' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown" && \
  ! grep -Eq 'bak run all|"\$BAK" run all' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown"; then
  ok "sync-shutdown uses change scan + defer (no blind bak run all)"
else
  bad "sync-shutdown missing changed/defer policy"
fi
if grep -Fq 'sync-shutdown.log' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown" && \
  grep -Fq '>>"$LOG"' "$DOTFILES_ROOT/bin/.local/bin/sync-shutdown" && \
  grep -Fq 'Tracing sync-shutdown' "$DOTFILES_ROOT/install/README.md"; then
  ok "sync-shutdown durable log + README agent recipe"
else
  bad "sync-shutdown log file wiring or README recipe missing"
fi
if grep -Fq 'cmd_changed' "$DOTFILES_ROOT/bin/.local/bin/bak-sh" && \
  grep -Fq 'cmd_pending_bytes' "$DOTFILES_ROOT/bin/.local/bin/bak-sh" && \
  grep -Fq 'cmd_shutdown_push' "$DOTFILES_ROOT/bin/.local/bin/bak-sh"; then
  ok "bak has changed/pending-bytes/shutdown-push"
else
  bad "bak missing changed/pending-bytes/shutdown-push helpers"
fi
# Prebuilt Rust bak / boot-agent: the release pin (parsed, never sourced, by install/bak-prebuilt.sh) and its helper.
_pin=$DOTFILES_ROOT/install/bak-release.env
if [ -f "$_pin" ]; then
  ok "file install/bak-release.env"
  _pin_extra=$(grep -Ev '^[[:space:]]*(#|$)' "$_pin" | grep -Ev '^BAK_RELEASE_(VERSION|SHA256_BAK|SHA256_AGENT)=' || true)
  _pin_dup=
  for _k in BAK_RELEASE_VERSION BAK_RELEASE_SHA256_BAK BAK_RELEASE_SHA256_AGENT; do
    [ "$(grep -c "^$_k=" "$_pin")" -eq 1 ] || _pin_dup="$_pin_dup $_k"
  done
  if [ -z "$_pin_extra" ] && [ -z "$_pin_dup" ]; then
    ok "bak-release.env: only VERSION/SHA256_BAK/SHA256_AGENT, each once"
  else
    bad "bak-release.env: unexpected lines or keys not exactly once:${_pin_dup} $(printf '%s' "$_pin_extra" | tr '\n' '|')"
  fi
  # Values as the installer reads them (the file only: never the environment).
  _pin_get() { ( unset BAK_RELEASE_VERSION BAK_RELEASE_SHA256_BAK BAK_RELEASE_SHA256_AGENT; . "$DOTFILES_ROOT/install/bak-prebuilt.sh"; bak_release_file_get "$_pin" "$1" ); }
  _pv=$(_pin_get BAK_RELEASE_VERSION); _psb=$(_pin_get BAK_RELEASE_SHA256_BAK); _psa=$(_pin_get BAK_RELEASE_SHA256_AGENT)
  if [ -z "$_pv" ] || printf '%s\n' "$_pv" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?'; then
    ok "bak-release.env: version empty or semver (${_pv:-<none pinned>})"
  else
    bad "bak-release.env: BAK_RELEASE_VERSION '$_pv' is not X.Y.Z"
  fi
  _pin_hex=1
  for _h in "$_psb" "$_psa"; do
    [ -z "$_h" ] || printf '%s\n' "$_h" | grep -Eqx '[0-9a-f]{64}' || _pin_hex=
  done
  if [ -n "$_pin_hex" ]; then ok "bak-release.env: sha256 values empty or 64 lowercase hex"; else bad "bak-release.env: a sha256 is not 64 lowercase hex"; fi
  if { [ -z "$_pv" ] && [ -z "$_psb" ] && [ -z "$_psa" ]; } || { [ -n "$_pv" ] && [ -n "$_psb" ] && [ -n "$_psa" ]; }; then
    ok "bak-release.env: consistent (all empty or all set)"
  else
    bad "bak-release.env: version and both sha256 values must be all empty or all set"
  fi
else
  bad "missing: install/bak-release.env"
fi
if sh -n "$DOTFILES_ROOT/install/bak-prebuilt.sh" 2>/dev/null && grep -q '^install_bak_prebuilt()' "$DOTFILES_ROOT/install/bak-prebuilt.sh" \
  && grep -Fq '. "$INSTALL_DIR/bak-prebuilt.sh"' "$DOTFILES_ROOT/install/main.sh"; then
  ok "install/bak-prebuilt.sh (syntax, sourced by main.sh)"
else
  bad "install/bak-prebuilt.sh: syntax error, or not sourced by main.sh"
fi
if [ -f "$DOTFILES_ROOT/install/vm/check-browser-restore.sh" ]; then
  if sh -n "$DOTFILES_ROOT/install/vm/check-browser-restore.sh" 2>/dev/null; then
    ok "script install/vm/check-browser-restore.sh (syntax)"
  else
    bad "syntax error: install/vm/check-browser-restore.sh"
  fi
else
  bad "missing: install/vm/check-browser-restore.sh"
fi
if [ -f "$DOTFILES_ROOT/install/vm/run-golden-migration-e2e.sh" ]; then
  if bash -n "$DOTFILES_ROOT/install/vm/run-golden-migration-e2e.sh" 2>/dev/null; then
    ok "script install/vm/run-golden-migration-e2e.sh (syntax)"
  else
    bad "syntax error: install/vm/run-golden-migration-e2e.sh"
  fi
else
  bad "missing: install/vm/run-golden-migration-e2e.sh"
fi
if [ -x "$DOTFILES_ROOT/restic/.config/backup/history-browse-export.py" ] || \
  [ -f "$DOTFILES_ROOT/restic/.config/backup/history-browse-export.py" ]; then
  python3 -m py_compile "$DOTFILES_ROOT/restic/.config/backup/history-browse-export.py" 2>/dev/null && \
    ok "history-browse-export.py compiles" || bad "history-browse-export.py syntax error"
else
  bad "missing history-browse-export.py"
fi
if [ -f "$DOTFILES_ROOT/bin/.local/bin/boot-history-push" ]; then
  sh -n "$DOTFILES_ROOT/bin/.local/bin/boot-history-push" 2>/dev/null && ok "boot-history-push (syntax)" || \
    bad "syntax error: boot-history-push"
fi
if grep -Fq 'history_browse_run' "$DOTFILES_ROOT/bin/.local/bin/bak-sh"; then
  ok "bak wires history-browse-push after browse-push"
else
  bad "bak missing history_browse_run hook"
fi

# sync feature wiring (bar icon, sync-before-shutdown, menu override) reached by the one-liner via stow
if [ -f "$HOME/.local/bin/sync-shutdown" ] || [ -L "$HOME/.local/bin/sync-shutdown" ]; then
  ok "cmd sync-shutdown linked"
else
  bad "sync-shutdown not linked into ~/.local/bin (stow -R bin)"
fi
if [ -L "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" ]; then
  ok "omarchy-menu.jsonc is stow symlink"
else
  bad "omarchy-menu.jsonc should be symlink to dotfiles (stow omarchy)"
fi
if [ -e "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" ] && \
  grep -Fq 'sync-shutdown' "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"; then
  ok "omarchy menu routes shutdown/reboot through sync-shutdown"
else
  bad "omarchy-menu.jsonc override missing (stow omarchy)"
fi
# boot-agent is built by module boot-agent; only exercise it when installed (read-only, no keys touched)
if [ -x "$HOME/.local/bin/boot-agent" ]; then
  if "$HOME/.local/bin/boot-agent" --help >/dev/null 2>&1; then
    ok "boot-agent --help"
  else
    bad "boot-agent installed but --help fails"
  fi
else
  warn "boot-agent not installed (module boot-agent; needs the boot repo from module repos)"
fi
if grep -Fq 'sync-status.sh' "$HOME/.config/omarchy/shell.json" 2>/dev/null; then
  ok "bar has the sync status module"
else
  bad "shell.json has no sync module"
fi

# mpv: stowed common config + generated per-machine gpu.conf matching the detected GPU vendor
if [ -L "$HOME/.config/mpv/mpv.conf" ] \
  && case "$(readlink -f "$HOME/.config/mpv/mpv.conf")" in "$DOTFILES_ROOT"/mpv/*) true ;; *) false ;; esac; then
  ok "mpv.conf is stow symlink into the repo"
else
  bad "~/.config/mpv/mpv.conf should be a symlink into dotfiles (stow mpv)"
fi
if [ -f "$HOME/.config/mpv/gpu.conf" ]; then
  # shellcheck disable=SC1091
  _mpv_hw_want=$( (. "$DOTFILES_ROOT/install/60-apps.sh"; _mpv_hwdec_for_gpu) )
  _mpv_hw_have=$(sed -n 's/^hwdec=//p' "$HOME/.config/mpv/gpu.conf")
  if [ "$_mpv_hw_have" = "$_mpv_hw_want" ]; then
    ok "mpv gpu.conf hwdec=$_mpv_hw_have matches detected GPU"
  else
    bad "mpv gpu.conf hwdec=$_mpv_hw_have, detected GPU wants $_mpv_hw_want (rerun module apps)"
  fi
else
  bad "missing ~/.config/mpv/gpu.conf (module apps)"
fi

if sh "$DOTFILES_ROOT/install/tests/bak-chunker.sh"; then ok "bak chunker alignment + push guard"; else bad "bak chunker alignment + push guard"; fi
if [ -f "$DOTFILES_ROOT/install/tests/secrets.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/secrets.sh" >/dev/null 2>&1; then ok "secrets bundle: allowlist, stamp, passphrase file"; else bad "secrets bundle: allowlist, stamp, passphrase file"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/drift.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/drift.sh" >/dev/null 2>&1; then ok "config drift: mise/shell.json/git/hooks stow"; else bad "config drift: mise/shell.json/git/hooks stow"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/apps.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/apps.sh" >/dev/null 2>&1; then ok "apps/devtools groups"; else bad "apps/devtools groups"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/coverage.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/coverage.sh" >/dev/null 2>&1; then ok "bak coverage: databases, downloads, home, agent state"; else bad "bak coverage: databases, downloads, home, agent state"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/syncstatus.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/syncstatus.sh" >/dev/null 2>&1; then ok "bar sync status: first backup pending, VM push"; else bad "bar sync status: first backup pending, VM push"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/restore.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/restore.sh" >/dev/null 2>&1; then ok "bak restore robustness"; else bad "bak restore robustness"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/bak-prebuilt.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/bak-prebuilt.sh" >/dev/null 2>&1; then ok "prebuilt bak installer: pin, sha256, --version, atomic"; else bad "prebuilt bak installer: pin, sha256, --version, atomic"; fi; fi
if [ -f "$DOTFILES_ROOT/install/tests/vmrig.sh" ]; then if sh "$DOTFILES_ROOT/install/tests/vmrig.sh" >/dev/null 2>&1; then ok "VM rig: parity, feeder, a2z dry run"; else bad "VM rig: parity, feeder, a2z dry run"; fi; fi

if [ "$fail" -ne 0 ]; then
  printf '\n%s\n' "tests FAILED"
  exit 1
fi
printf '\n%s\n' "tests passed"
