#!/bin/sh
# Regression for the "apps the host has but the installer never installed" groups in install/60-apps.sh and
# install/65-devtools.sh: exact package lists, idempotency (a second call installs nothing), one failing package
# never stops the others, voxtype stow package (and its absence), sshd, git-lfs, uv tools.
# Stubs only (pacman/omarchy/systemctl/sudo/uv/voxtype/git-lfs under a temp PATH, HOME in a temp dir): no network,
# no sudo, never touches the real $HOME. Usage: ./install/tests/apps.sh
set -u
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }

T=$(mktemp -d "${TMPDIR:-/tmp}/apps-test.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
S=$T/state; BIN=$T/bin
mkdir -p "$S" "$BIN" "$T/home"
export HOME=$T/home XDG_DATA_HOME=$T/home/.local/share XDG_CACHE_HOME=$T/home/.cache
unset XDG_CONFIG_HOME
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
export STUB_STATE=$S

# --- stubs -------------------------------------------------------------------------------------------------
cat >"$BIN/pacman" <<'EOF'
#!/bin/sh
case "$1" in
  -Q) grep -qx "$2" "$STUB_STATE/installed" 2>/dev/null ;;
  -Rdd) # any removal is logged (tests assert there is none)
    [ -n "${STUB_NO_RM:-}" ] && exit 1
    echo "pacman -Rdd $3" >>"$STUB_STATE/calls"; grep -vx "$3" "$STUB_STATE/installed" >"$STUB_STATE/installed.new"; mv "$STUB_STATE/installed.new" "$STUB_STATE/installed" ;;
esac
EOF
cat >"$BIN/omarchy" <<'EOF'
#!/bin/sh
# omarchy pkg add X | omarchy pkg aur add X ; STUB_FAIL="a b" makes those packages fail
[ "$1" = pkg ] || exit 0
kind=repo; shift
[ "$1" = aur ] && { kind=aur; shift; }
shift # add
for f in ${STUB_FAIL:-}; do [ "$f" = "$1" ] && { echo "$kind-fail $1" >>"$STUB_STATE/calls"; exit 1; }; done
echo "$kind $1" >>"$STUB_STATE/calls"
echo "$1" >>"$STUB_STATE/installed"
EOF
cat >"$BIN/systemctl" <<'EOF'
#!/bin/sh
# state: "scope:unit" = enabled, "active:scope:unit" = running. STUB_NO_USERMGR=1: no user manager;
# STUB_NO_START=1: start fails (no graphical session).
scope=sys; [ "$1" = --user ] && { scope=user; shift; }
cmd=$1; shift
unit=; now=; for a in "$@"; do case "$a" in --now) now=1 ;; -*) ;; *) unit=$a ;; esac; done
[ "$scope" = user ] && [ -n "${STUB_NO_USERMGR:-}" ] && exit 1
case "$cmd" in
  show-environment) exit 0 ;;
  is-enabled) grep -qx "$scope:$unit" "$STUB_STATE/units" 2>/dev/null ;;
  is-active) grep -qx "active:$scope:$unit" "$STUB_STATE/units" 2>/dev/null ;;
  enable)
    echo "systemctl $scope enable $*" >>"$STUB_STATE/calls"; echo "$scope:$unit" >>"$STUB_STATE/units"
    if [ -n "$now" ]; then [ -n "${STUB_NO_START:-}" ] && exit 1; echo "active:$scope:$unit" >>"$STUB_STATE/units"; fi ;;
  start)
    echo "systemctl $scope start $*" >>"$STUB_STATE/calls"
    [ -n "${STUB_NO_START:-}" ] && exit 1
    echo "active:$scope:$unit" >>"$STUB_STATE/units" ;;
  reload|restart) echo "systemctl $scope $cmd $*" >>"$STUB_STATE/calls" ;;
  disable)
    echo "systemctl $scope disable $*" >>"$STUB_STATE/calls"
    grep -vx "$scope:$unit" "$STUB_STATE/units" | grep -vx "active:$scope:$unit" >"$STUB_STATE/units.n" 2>/dev/null; mv "$STUB_STATE/units.n" "$STUB_STATE/units" ;;
  *) exit 0 ;;
esac
EOF
cat >"$BIN/sshd" <<'EOF'
#!/bin/sh
# sshd -t (config test) / sshd -T (effective settings); STUB_SSHD_BADCONF=1 fails -t, STUB_SSHD_PW=yes reports passwords allowed
case "$1" in
  -t) echo "sshd -t" >>"$STUB_STATE/calls"; [ -n "${STUB_SSHD_BADCONF:-}" ] && exit 255; exit 0 ;;
  -T) echo "sshd -T" >>"$STUB_STATE/calls"; printf 'port 22\npasswordauthentication %s\npermitrootlogin no\n' "${STUB_SSHD_PW:-no}" ;;
esac
EOF
cat >"$BIN/sudo" <<'EOF'
#!/bin/sh
echo "sudo $*" >>"$STUB_STATE/calls"
exec "$@"
EOF
cat >"$BIN/uv" <<'EOF'
#!/bin/sh
[ "$1" = tool ] || exit 0
case "$2" in
  list) while read -r n; do printf '%s v1.0\n- %s\n' "$n" "$n"; done <"$STUB_STATE/uvtools" 2>/dev/null; exit 0 ;;
  install)
    for f in ${STUB_FAIL_UV:-}; do [ "$f" = "$3" ] && { echo "uv-fail $3" >>"$STUB_STATE/calls"; exit 1; }; done
    echo "uv $3" >>"$STUB_STATE/calls"; echo "$3" >>"$STUB_STATE/uvtools" ;;
esac
EOF
cat >"$BIN/git-lfs" <<'EOF'
#!/bin/sh
echo "git-lfs $*" >>"$STUB_STATE/calls"
git config --global filter.lfs.clean "git-lfs clean -- %f"
EOF
cat >"$BIN/voxtype" <<'EOF'
#!/bin/sh
# voxtype setup --download --model NAME ...
echo "voxtype $*" >>"$STUB_STATE/calls"
while [ $# -gt 0 ]; do [ "$1" = --model ] && m=$2; shift; done
d="${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models"; mkdir -p "$d"; echo model >"$d/ggml-$m.bin"
EOF
printf '#!/bin/sh\nexit 0\n' >"$BIN/sleep"
printf '#!/bin/sh\nexec "$@"\n' >"$BIN/pkexec"
chmod +x "$BIN"/*
REAL_PATH=$PATH
PATH=$BIN:$REAL_PATH; export PATH
# voxtype stub only exists once the "package" is installed; pacman -Q state decides, command -v needs the file: keep it.

# Restricted PATH for the whole run: stubs + the few real tools the modules use, so a real gcloud/mise/warp-cli/docker is never reached.
SYS=$T/sys; mkdir -p "$SYS"
for c in sh cat grep sed head tail cmp rm mkdir mv cp date wc tr cut ls id mktemp dirname basename uname stow git getent tee sort find chmod ln readlink env awk; do
  p=$(PATH=$REAL_PATH command -v "$c" 2>/dev/null) && [ -x "$p" ] && ln -sf "$p" "$SYS/$c"
done
PATH=$BIN:$SYS; export PATH

reset() {
  rm -rf "$S"; mkdir -p "$S"; : >"$S/calls"; : >"$S/installed"; : >"$S/units"; : >"$S/uvtools"
  rm -rf "$HOME/.config" "$HOME/.local" "$HOME/.gitconfig" "$HOME/.cache"
  unset STUB_FAIL STUB_FAIL_UV VOXTYPE_MODEL STUB_NO_USERMGR STUB_NO_START STUB_NO_RM DEVTOOLS_SSHD STUB_SSHD_BADCONF STUB_SSHD_PW
  SSHD_DROPIN_DIR="$S/sshd_config.d"; export SSHD_DROPIN_DIR
}
calls() { cat "$S/calls"; }
ncalls() { wc -l <"$S/calls" | tr -d ' '; }

# shellcheck disable=SC1091
. "$ROOT/install/lib.sh"
. "$ROOT/install/25-git.sh"
. "$ROOT/install/60-apps.sh"
. "$ROOT/install/65-devtools.sh"
DOTFILES_ROOT=$T/dotfiles; export DOTFILES_ROOT   # per-test below

want() { # want "<name>" "<expected calls, newline separated>"  (compares the call log)
  _w=$(printf '%s\n' "$2")
  if [ "$(calls)" = "$_w" ]; then ok "$1"; else bad "$1: got [$(calls | tr '\n' ',')] want [$(printf '%s' "$2" | tr '\n' ',')]"; fi
}

# 1. browsers -----------------------------------------------------------------------------------------------
reset
_apps_browsers >/dev/null 2>&1
want "browsers: exact list" "repo google-chrome
repo brave-bin
repo firefox"
n=$(ncalls); _apps_browsers >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "browsers: second call installs nothing" || bad "browsers: second call installed again"

# 2. desktop apps -------------------------------------------------------------------------------------------
reset
_apps_desktop >/dev/null 2>&1
want "desktop apps: exact list" "repo cursor-bin
repo signal-desktop
repo obs-studio
repo kdenlive
repo xournalpp
repo spotify"
n=$(ncalls); _apps_desktop >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "desktop apps: second call installs nothing" || bad "desktop apps: second call installed again"

# 3. one failing package never stops the others -------------------------------------------------------------
reset
STUB_FAIL="brave-bin"; export STUB_FAIL
out=$(_apps_browsers 2>&1); rc=$?
[ "$rc" = 0 ] && ok "browsers: failing package keeps rc 0" || bad "browsers: rc $rc after a failure"
printf '%s' "$out" | grep -q 'failed: brave-bin' && ok "browsers: failure warned" || bad "browsers: no warning for brave-bin"
grep -qx firefox "$S/installed" && grep -qx google-chrome "$S/installed" && ! grep -qx brave-bin "$S/installed" \
  && ok "browsers: the others still installed" || bad "browsers: others not installed after a failure"

# 4. host extras: grok-bot owe owe-lockfeed + owed.service ---------------------------------------------------
reset
out=$(_apps_host_extras 2>&1)
want "host extras: exact list + owed.service enabled (user)" "repo grok-bot
repo owe
repo owe-lockfeed
systemctl user enable --now owed.service"
n=$(ncalls); _apps_host_extras >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "host extras: second call changes nothing" || bad "host extras: second call acted again"
reset; STUB_FAIL="owe"; export STUB_FAIL
out=$(_apps_host_extras 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx grok-bot "$S/installed" && grep -qx owe-lockfeed "$S/installed" && ! grep -q owed.service "$S/calls"; } \
  && ok "host extras: failed owe skips only owed.service" || bad "host extras: failure handling wrong ($rc)"

# 5. devtools packages --------------------------------------------------------------------------------------
reset
_devtools_pkgs >/dev/null 2>&1
want "devtools: exact repo list (no AUR, no gcloud)" "repo git-lfs
repo clang
repo llvm
repo just
repo speedtest-cli"
n=$(ncalls); _devtools_pkgs >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "devtools: second call installs nothing" || bad "devtools: second call installed again"
reset; STUB_FAIL="clang"; export STUB_FAIL
_devtools_pkgs >/dev/null 2>&1; rc=$?
{ [ "$rc" = 0 ] && grep -qx just "$S/installed" && grep -qx speedtest-cli "$S/installed" && grep -qx llvm "$S/installed"; } \
  && ok "devtools: a failing clang does not stop the rest" || bad "devtools: failure stopped the others ($rc)"

# 5b. gcloud: the AUR only has google-cloud-cli-lite (provides + conflicts with the full name) ---------------------
reset
_gcloud_cli >/dev/null 2>&1
want "gcloud: nothing installed -> google-cloud-cli-lite (never the full name)" "aur google-cloud-cli-lite"
n=$(ncalls); _gcloud_cli >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "gcloud: second call installs nothing" || bad "gcloud: second call acted again"
reset; echo google-cloud-cli-lite >"$S/installed"
_gcloud_cli >/dev/null 2>&1
[ "$(ncalls)" = 0 ] && grep -qx google-cloud-cli-lite "$S/installed" \
  && ok "gcloud: -lite already installed -> nothing done, -lite never removed" || bad "gcloud: touched an installed -lite ($(calls | tr '\n' ','))"
reset; echo google-cloud-cli >"$S/installed"
_gcloud_cli >/dev/null 2>&1
[ "$(ncalls)" = 0 ] && ok "gcloud: full package already installed -> nothing done" || bad "gcloud: touched an installed full package"
reset; printf '#!/bin/sh\nexit 0\n' >"$BIN/gcloud"; chmod +x "$BIN/gcloud"
_gcloud_cli >/dev/null 2>&1; rm -f "$BIN/gcloud"
[ "$(ncalls)" = 0 ] && ok "gcloud: a gcloud that is not a pacman package is left alone" || bad "gcloud: installed over a foreign gcloud"
reset; STUB_FAIL="google-cloud-cli-lite"; export STUB_FAIL
out=$(_gcloud_cli 2>&1); rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'failed: google-cloud-cli-lite'; } && ok "gcloud: failed install warns, rc 0" || bad "gcloud: failure handling ($rc)"
# whatever happens, no code path asks for the full name, the old plugin package or removes anything
reset; _gcloud_cli >/dev/null 2>&1; _devtools_pkgs >/dev/null 2>&1; _devtools_gke_plugin >/dev/null 2>&1
{ ! grep -qxE '(repo|aur) google-cloud-cli' "$S/calls" && ! grep -q 'gke-gcloud-auth-plugin' "$S/calls" && ! grep -q 'Rdd' "$S/calls"; } \
  && ok "gcloud: the full name / old GKE plugin package are never requested, nothing is removed" || bad "gcloud: forbidden call in $(calls | tr '\n' ',')"
grep -nE 'google-cloud-cli-gke|_gcloud_full_cli|Rdd' "$ROOT/install/60-apps.sh" "$ROOT/install/65-devtools.sh" | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' >/dev/null \
  && bad "install code still mentions the gone package / migration path" || ok "install code has no migration path or old plugin package left"

# 5c. GKE auth plugin: warn once, never install, never fail --------------------------------------------------------
reset
out=$(_devtools_gke_plugin 2>&1); rc=$?
{ [ "$rc" = 0 ] && [ "$(ncalls)" = 0 ] && [ "$(printf '%s\n' "$out" | grep -c '^warn: gke-gcloud-auth-plugin missing')" = 1 ] && printf '%s' "$out" | grep -q 'no longer packaged on the AUR'; } \
  && ok "gke plugin: missing -> one warn naming the AUR removal, nothing installed, rc 0" || bad "gke plugin: missing handling ($rc: $out)"
printf '#!/bin/sh\nexit 0\n' >"$BIN/gke-gcloud-auth-plugin"; chmod +x "$BIN/gke-gcloud-auth-plugin"
out=$(_devtools_gke_plugin 2>&1); rc=$?; rm -f "$BIN/gke-gcloud-auth-plugin"
{ [ "$rc" = 0 ] && ! printf '%s' "$out" | grep -q '^warn' && printf '%s' "$out" | grep -q 'present'; } \
  && ok "gke plugin: present -> logged, no warning" || bad "gke plugin: present handling ($rc)"

# 6. git lfs install ----------------------------------------------------------------------------------------
reset
_devtools_git_lfs >/dev/null 2>&1   # git-lfs binary stub exists on PATH
want "git-lfs: installs the user filters once, never into the current repo" "git-lfs install --skip-repo"
_devtools_git_lfs >/dev/null 2>&1
[ "$(ncalls)" = 1 ] && ok "git-lfs: second call is a no-op" || bad "git-lfs: ran twice"

# 7. uv tools -----------------------------------------------------------------------------------------------
reset
_devtools_uv_tools >/dev/null 2>&1
want "uv tools: exact list" "uv browser-use
uv git-filter-repo"
_devtools_uv_tools >/dev/null 2>&1
[ "$(ncalls)" = 2 ] && ok "uv tools: second call installs nothing" || bad "uv tools: reinstalled"
reset; STUB_FAIL_UV="browser-use"; export STUB_FAIL_UV
out=$(_devtools_uv_tools 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx git-filter-repo "$S/uvtools"; } && printf '%s' "$out" | grep -q 'failed: uv tool browser-use' \
  && ok "uv tools: failure of one does not stop the other" || bad "uv tools: failure handling wrong ($rc)"
# no uv on PATH: warn, rc 0, nothing attempted
reset
mkdir -p "$T/empty"
out=$(PATH=$T/empty; _devtools_uv_tools 2>&1); rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'uv missing' && [ "$(ncalls)" = 0 ]; } \
  && ok "uv tools: missing uv warns and continues" || bad "uv tools: missing uv handling ($rc)"

# 8. sshd ---------------------------------------------------------------------------------------------------
reset
_devtools_sshd >/dev/null 2>&1
want "sshd: openssh + key-only drop-in written first, then enable --now via sudo" "repo openssh
sudo mkdir -p $SSHD_DROPIN_DIR
sudo tee $SSHD_DROPIN_DIR/10-dotfiles-hardening.conf
sudo systemctl enable --now sshd.service
systemctl sys enable --now sshd.service
sudo sshd -t
sshd -t
sudo sshd -T
sshd -T"
{ grep -q '^PasswordAuthentication no' "$SSHD_DROPIN_DIR/10-dotfiles-hardening.conf" && grep -q '^KbdInteractiveAuthentication no' "$SSHD_DROPIN_DIR/10-dotfiles-hardening.conf" && grep -q '^PermitRootLogin no' "$SSHD_DROPIN_DIR/10-dotfiles-hardening.conf"; } \
  && ok "sshd: drop-in disables password, keyboard-interactive and root login" || bad "sshd: drop-in content wrong"
reset; DEVTOOLS_SSHD=0 _devtools_sshd >/dev/null 2>&1
[ "$(ncalls)" = 0 ] && ok "sshd: DEVTOOLS_SSHD=0 skips everything" || bad "sshd: DEVTOOLS_SSHD=0 still acted ($(calls | tr '\n' ','))"
reset; chmod 500 "$S" 2>/dev/null; SSHD_DROPIN_DIR=/proc/nonexistent/x _devtools_sshd >/dev/null 2>&1; chmod 700 "$S" 2>/dev/null
calls | grep -q 'enable --now sshd' && bad "sshd: enabled although the hardening drop-in could not be written" || ok "sshd: fails closed when the drop-in cannot be written"
reset
_devtools_sshd >/dev/null 2>&1
n=$(ncalls); _devtools_sshd >/dev/null 2>&1
if calls | tail -n +$((n + 1)) | grep -Eq 'tee|enable|reload|restart|disable'; then bad "sshd: acted again when already enabled"; else ok "sshd: second call writes/enables/reloads nothing (only re-verifies)"; fi
reset; printf 'sys:sshd.service\nactive:sys:sshd.service\n' >"$S/units"
_devtools_sshd >/dev/null 2>&1
if calls | grep -q 'reload sshd.service'; then ok "sshd: running sshd is validated and reloaded when the drop-in is newly written"; else bad "sshd: no reload after writing the drop-in ($(calls | tr '\n' ','))"; fi
reset; STUB_SSHD_BADCONF=1 _devtools_sshd >/dev/null 2>&1
if calls | grep -q 'reload'; then bad "sshd: reloaded despite a failing sshd -t"; else ok "sshd: a failing sshd -t never reloads"; fi
reset; printf 'sys:sshd.service\nactive:sys:sshd.service\n' >"$S/units"; STUB_SSHD_PW=yes _devtools_sshd >/dev/null 2>&1
if calls | grep -q 'disable --now sshd.service'; then ok "sshd: positive passwordauthentication yes turns sshd off"; else bad "sshd: password-yes not handled"; fi
reset; _devtools_sshd >/dev/null 2>&1
if calls | grep -q 'disable'; then bad "sshd: disabled although verification was key-only"; else ok "sshd: verified key-only is left running"; fi

# 9. voxtype: package present -------------------------------------------------------------------------------
reset
rm -rf "$T/dotfiles"; mkdir -p "$T/dotfiles"; cp -R "$ROOT/voxtype" "$T/dotfiles/voxtype"
mkdir -p "$HOME/.config/voxtype"; echo '# pre-existing, differs' >"$HOME/.config/voxtype/config.toml"
_apps_voxtype >"$T/vox.out" 2>&1
want "voxtype: packages, model download, user unit" "repo voxtype-bin
repo wtype
voxtype setup --download --model base.en --quiet --no-post-install
systemctl user enable --now voxtype.service"
[ -L "$HOME/.config/voxtype/config.toml" ] && [ -L "$HOME/.config/systemd/user/voxtype.service" ] \
  && ok "voxtype: config + unit stowed as links" || bad "voxtype: stow links missing"
{ [ -d "$HOME/.config/systemd" ] && [ ! -L "$HOME/.config/systemd" ] && [ ! -L "$HOME/.config/voxtype" ]; } \
  && ok "voxtype: no folding (config dirs stay real)" || bad "voxtype: a config dir was folded into the repo"
ls "$HOME/.config/voxtype"/config.toml.bak.* >/dev/null 2>&1 && ok "voxtype: differing pre-existing config backed up" || bad "voxtype: pre-existing config not backed up"
n=$(ncalls); _apps_voxtype >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "voxtype: second call installs/downloads/enables nothing" || bad "voxtype: second call acted again ($(calls | tail -n +$((n+1)) | tr '\n' ','))"

# 10. voxtype: stow package absent is tolerated ---------------------------------------------------------------
reset
rm -rf "$T/dotfiles"; mkdir -p "$T/dotfiles"   # no voxtype/ here
out=$(_apps_voxtype 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'user enable --now voxtype.service' "$S/calls" && printf '%s' "$out" | grep -q 'package absent'; } \
  && ok "voxtype: absent stow package tolerated (packaged unit enabled)" || bad "voxtype: absent package handling ($rc)"
# model name follows the stowed config
reset
rm -rf "$T/dotfiles"; mkdir -p "$T/dotfiles"; cp -R "$ROOT/voxtype" "$T/dotfiles/voxtype"
sed -i 's/^model = .*/model = "small.en"/' "$T/dotfiles/voxtype/.config/voxtype/config.toml"
_apps_voxtype >/dev/null 2>&1
grep -qx 'voxtype setup --download --model small.en --quiet --no-post-install' "$S/calls" \
  && ok "voxtype: model taken from the stowed config" || bad "voxtype: model not taken from config"

# 11. the repo's voxtype package ------------------------------------------------------------------------------
V=$ROOT/voxtype/.config
if [ -f "$V/systemd/user/voxtype.service" ] && [ -f "$V/voxtype/config.toml" ]; then
  grep -q '^ExecStart=/usr/bin/voxtype daemon' "$V/systemd/user/voxtype.service" && ok "voxtype package: unit runs the daemon" || bad "voxtype package: unit ExecStart"
  if grep -iE '^[^#]*(api[_-]?key|token|secret|password|passwd)[[:space:]]*=' "$V/voxtype/config.toml" "$V/systemd/user/voxtype.service" >/dev/null; then
    bad "voxtype package: secret-looking value"
  else ok "voxtype package: no secret-looking values"; fi
else
  bad "voxtype package files missing"
fi

# 11b. enabled-but-stopped units are started again; no user manager / no session never fails ---------------------
reset
echo "user:owed.service" >>"$S/units"      # enabled, not active
out=$(_user_unit_enable owed.service 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx 'systemctl user start owed.service' "$S/calls"; } \
  && ok "user unit: enabled but inactive is started" || bad "user unit: not started ($rc)"
n=$(ncalls); _user_unit_enable owed.service >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "user unit: active unit left alone" || bad "user unit: touched an active unit"
reset; echo "user:owed.service" >>"$S/units"; STUB_NO_START=1; export STUB_NO_START
out=$(_user_unit_enable owed.service 2>&1); rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'did not start'; } \
  && ok "user unit: failed start warns, rc 0" || bad "user unit: failed start handling ($rc)"
reset; STUB_NO_USERMGR=1; export STUB_NO_USERMGR
out=$(_user_unit_enable voxtype.service 2>&1); rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'no systemd user manager' && [ "$(ncalls)" = 0 ]; } \
  && ok "user unit: no user manager warns once and moves on" || bad "user unit: no-manager handling ($rc)"
reset; STUB_NO_START=1; export STUB_NO_START
out=$(_user_unit_enable voxtype.service 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx 'user:voxtype.service' "$S/units"; } \
  && ok "user unit: enable without a session still wires the unit" || bad "user unit: enable fallback ($rc)"

# 11c. install_apps / install_devtools end to end (stubs only) ---------------------------------------------------
e2e() { # e2e <function>: run it like main.sh does (own subshell, set -e), stub PATH only
  ( PATH=$BIN:$SYS; MPV_CONF_DIR=$T/mpvconf; DOTFILES_ROOT=$T/dotfiles; export PATH MPV_CONF_DIR DOTFILES_ROOT; set -e; "$1" ) >"$T/e2e.out" 2>&1
}
pos() { grep -nx "$1" "$S/calls" | head -n1 | cut -d: -f1; } # first line number of a call
before() { # before A B C...: the calls first appear in this order
  _prev=0
  for _c in "$@"; do
    _n=$(pos "$_c"); [ -n "$_n" ] && [ "$_n" -gt "$_prev" ] || return 1
    _prev=$_n
  done
}
reset
rm -rf "$T/dotfiles"; mkdir -p "$T/dotfiles"; cp -R "$ROOT/voxtype" "$T/dotfiles/voxtype"
e2e install_apps; rc=$?
[ "$rc" = 0 ] && ok "install_apps end to end: rc 0" || bad "install_apps end to end: rc $rc ($(tail -n 3 "$T/e2e.out" | tr '\n' '|'))"
before 'repo google-chrome' 'repo cursor-bin' 'repo voxtype-bin' 'repo grok-bot' \
  && ok "install_apps end to end: groups run in order (browsers, desktop, voxtype, host extras)" || bad "install_apps: group order wrong: $(calls | tr '\n' ',')"
miss=
for p in $APPS_BROWSER_PKGS $APPS_DESKTOP_PKGS $APPS_VOXTYPE_PKGS $APPS_HOST_PKGS; do grep -qx "$p" "$S/installed" || miss="$miss $p"; done
[ -z "$miss" ] && ok "install_apps end to end: every group package installed" || bad "install_apps: missing$miss"
{ grep -qx 'user:voxtype.service' "$S/units" && grep -qx 'user:owed.service' "$S/units"; } \
  && ok "install_apps end to end: voxtype and owed units enabled" || bad "install_apps: units not enabled"

reset
e2e install_devtools; rc=$?
[ "$rc" = 0 ] && ok "install_devtools end to end: rc 0" || bad "install_devtools end to end: rc $rc ($(tail -n 3 "$T/e2e.out" | tr '\n' '|'))"
before 'repo foot' 'repo docker' 'repo git-lfs' 'repo just' 'git-lfs install --skip-repo' 'uv browser-use' 'uv git-filter-repo' 'repo openssh' 'systemctl sys enable --now sshd.service' \
  && ok "install_devtools end to end: groups run in order (pkgs, git-lfs, uv tools, sshd)" || bad "install_devtools: group order wrong: $(calls | tr '\n' ',')"

# a failing group (non-zero return) must not stop the later groups, and the module still succeeds
reset; : >"$T/order"
(
  _apps_browsers() { echo browsers >>"$T/order"; return 1; }
  _apps_desktop() { echo desktop >>"$T/order"; }
  _apps_voxtype() { echo voxtype >>"$T/order"; return 1; }
  _apps_host_extras() { echo extras >>"$T/order"; }
  e2e install_apps
); rc=$?
[ "$rc" = 0 ] && [ "$(tr '\n' ' ' <"$T/order")" = "browsers desktop voxtype extras " ] \
  && ok "install_apps: a failing group does not stop the rest" || bad "install_apps: failing group stopped the module ($rc: $(tr '\n' ' ' <"$T/order"))"
reset; : >"$T/order"
(
  _devtools_pkgs() { echo pkgs >>"$T/order"; return 1; }
  _devtools_gke_plugin() { echo gke >>"$T/order"; return 1; }
  _devtools_git_lfs() { echo lfs >>"$T/order"; return 1; }
  _devtools_uv_tools() { echo uv >>"$T/order"; }
  _devtools_sshd() { echo sshd >>"$T/order"; return 1; }
  e2e install_devtools
); rc=$?
[ "$rc" = 0 ] && [ "$(tr '\n' ' ' <"$T/order")" = "pkgs gke lfs uv sshd " ] \
  && ok "install_devtools: a failing group does not stop the rest" || bad "install_devtools: failing group stopped the module ($rc: $(tr '\n' ' ' <"$T/order"))"

# 11d. git_lfs_setup (tier 1, install/25-git.sh) ---------------------------------------------------------------
reset
mkdir -p "$T/nolfs"
ln -sf "$(PATH=$REAL_PATH command -v git)" "$T/nolfs/git"
cp "$BIN/pacman" "$BIN/omarchy" "$BIN/sleep" "$T/nolfs/"
out=$( ( PATH=$T/nolfs:$SYS; export PATH; git_lfs_setup ) 2>&1 ); rc=$?
# the stub package manager cannot create the git-lfs binary: it must warn, never fail
{ [ "$rc" = 0 ] && grep -qx 'repo git-lfs' "$S/calls" && printf '%s' "$out" | grep -q 'still missing'; } \
  && ok "git_lfs_setup: installs the package once, warns (rc 0) when it still is not usable" || bad "git_lfs_setup without binary ($rc)"
reset
out=$(git_lfs_setup 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx 'git-lfs install --skip-repo' "$S/calls"; } && ok "git_lfs_setup: binary present, no filter yet: git lfs install --skip-repo" || bad "git_lfs_setup install ($rc)"
n=$(ncalls); git_lfs_setup >/dev/null 2>&1
[ "$(ncalls)" = "$n" ] && ok "git_lfs_setup: second call installs nothing" || bad "git_lfs_setup: acted twice"
reset
mkdir -p "$HOME/.config/git"; printf '[filter "lfs"]\n\tclean = git-lfs clean -- %%f\n' >"$HOME/.config/git/dotfiles.gitconfig"
printf '[include]\n\tpath = dotfiles.gitconfig\n' >"$HOME/.config/git/config"
( unset GIT_CONFIG_GLOBAL; XDG_CONFIG_HOME=$HOME/.config; export XDG_CONFIG_HOME; git_lfs_setup ) >/dev/null 2>&1
[ "$(ncalls)" = 0 ] && ok "git_lfs_setup: filters from the stowed dotfiles.gitconfig count as present" || bad "git_lfs_setup ignored the included lfs filter"
sed -n '/^install_git()/,$p' "$ROOT/install/25-git.sh" | grep -qx '  git_lfs_setup' \
  && ok "install_git (tier 1) calls git_lfs_setup" || bad "install_git does not call git_lfs_setup"

# 12. wiring + no duplicates with other modules -------------------------------------------------------------------
for f in _apps_browsers _apps_desktop _apps_voxtype _apps_host_extras; do
  sed -n '/^install_apps()/,$p' "$ROOT/install/60-apps.sh" | grep -q "^  $f\( ||.*\)\{0,1\}\$" && ok "install_apps calls $f" || bad "install_apps does not call $f"
done
for f in _devtools_pkgs _devtools_gke_plugin _devtools_git_lfs _devtools_uv_tools _devtools_sshd; do
  sed -n '/^install_devtools()/,$p' "$ROOT/install/65-devtools.sh" | grep -q "^  $f\( ||.*\)\{0,1\}\$" && ok "install_devtools calls $f" || bad "install_devtools does not call $f"
done
dups=
for p in $APPS_BROWSER_PKGS $APPS_DESKTOP_PKGS $APPS_VOXTYPE_PKGS $APPS_HOST_PKGS $DEVTOOLS_EXTRA_PKGS openssh; do
  for m in "$ROOT"/install/[0-9]*.sh; do
    case "$m" in */60-apps.sh|*/65-devtools.sh) continue ;; esac
    [ "$p" = git-lfs ] && case "$m" in */25-git.sh) continue ;; esac   # tier-1 git module installs it on purpose
    grep -E "_(repo|aur)_add[[:space:]]+$p([[:space:]]|\$)|pkg (aur )?add[[:space:]]+$p([[:space:]]|\$)" "$m" >/dev/null 2>&1 && dups="$dups $p($(basename "$m"))"
  done
done
[ -z "$dups" ] && ok "no package duplicated in another module" || bad "packages also installed elsewhere:$dups"

exit "$fail"
