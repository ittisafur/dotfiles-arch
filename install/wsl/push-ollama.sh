#!/bin/sh
# Run on Omarchy: download full Ollama linux-amd64 bundle, push to WSL, extract.
# Fixes truncated installs (missing llama-server / CUDA → CPU-only).
#
# Usage:
#   ./install/wsl/push-ollama.sh
#   REMOTE_WSL_SSH=wsl ./install/wsl/push-ollama.sh
#   OLLAMA_VERSION=0.40.16 ./install/wsl/push-ollama.sh   # pin (optional)
#   SKIP_FETCH=1 ./install/wsl/push-ollama.sh              # reuse local cache
#   SKIP_PUSH=1  ./install/wsl/push-ollama.sh              # already on WSL
#   SKIP_INSTALL=1 ./install/wsl/push-ollama.sh            # fetch+push only
#
# Resume: re-run the same command; curl -C - continues the .zst. Always
# re-request https://ollama.com/download/... (signed GitHub URLs expire ~1h).
# For flaky ISP: connect WARP on Omarchy, resume fetch, disconnect before push
# so Tailscale stays on the LAN path.

set -eu

SCRIPT_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
REMOTE_WSL_SSH=${REMOTE_WSL_SSH:-wsl}
CACHE_DIR="${OLLAMA_CACHE_DIR:-$HOME/.cache/ollama-dist}"
ARCHIVE_NAME="ollama-linux-amd64.tar.zst"
ARCHIVE_PATH="${CACHE_DIR}/${ARCHIVE_NAME}"
EXPECTED_BYTES=${OLLAMA_EXPECTED_BYTES:-1545767640}
DOWNLOAD_URL="https://ollama.com/download/${ARCHIVE_NAME}"
if [ -n "${OLLAMA_VERSION:-}" ]; then
  DOWNLOAD_URL="${DOWNLOAD_URL}?version=${OLLAMA_VERSION}"
fi

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_cmd curl
need_cmd zstd
need_cmd rsync
need_cmd ssh
need_cmd tar

mkdir -p "$CACHE_DIR"

fetch_archive() {
  log "fetch: ${DOWNLOAD_URL}"
  log "  -> ${ARCHIVE_PATH}"
  # -C - resumes; always hit ollama.com so the short-lived GitHub signature refreshes
  curl -fL --progress-bar \
    -C - \
    --retry 8 \
    --retry-all-errors \
    --retry-delay 5 \
    --connect-timeout 30 \
    -o "$ARCHIVE_PATH" \
    "$DOWNLOAD_URL" || die "download failed / incomplete — re-run to resume"
}

validate_archive() {
  need_cmd zstd
  [ -f "$ARCHIVE_PATH" ] || die "missing archive: $ARCHIVE_PATH"
  _sz=$(wc -c <"$ARCHIVE_PATH" | tr -d ' ')
  if [ "$_sz" -lt "$EXPECTED_BYTES" ]; then
    die "archive too small (${_sz} < ${EXPECTED_BYTES}) — truncated; re-run fetch (curl -C -)"
  fi
  if [ "$_sz" -gt $((EXPECTED_BYTES + 1048576)) ]; then
    warn "archive larger than expected (${_sz} > ${EXPECTED_BYTES}); continuing"
  fi
  log "validate: zstd -t (${_sz} bytes) — may take a minute"
  zstd -t "$ARCHIVE_PATH" >/dev/null || die "zstd test failed — corrupt archive; delete and re-fetch"
  # Member check after extract on WSL (full tar -t of 1.4G is too slow here).
  _sha=$(sha256sum "$ARCHIVE_PATH" | cut -d' ' -f1)
  if [ -n "${OLLAMA_SHA256:-}" ]; then
    [ "$_sha" = "$OLLAMA_SHA256" ] || die "sha256 mismatch (got $_sha, pinned $OLLAMA_SHA256) — refusing to install as root"
    log "validate: sha256 matches pinned OLLAMA_SHA256"
  else
    warn "OLLAMA_SHA256 not pinned; archive sha256=$_sha"
    warn "  compare with the release's sha256sum.txt, then re-run with OLLAMA_SHA256=$_sha to pin"
  fi
  log "validate: OK (size + zstd)"
}

push_archive() {
  log "push: rsync -> ${REMOTE_WSL_SSH}:.cache/ollama-dist/"
  ssh -o BatchMode=yes "$REMOTE_WSL_SSH" 'mkdir -p "$HOME/.cache/ollama-dist"'
  rsync -a --partial --inplace --progress \
    "$ARCHIVE_PATH" \
    "${REMOTE_WSL_SSH}:.cache/ollama-dist/${ARCHIVE_NAME}"
}

install_remote() {
  # Ollama has no auth: default to loopback. Opt in to a wider bind (e.g. the tailnet IP)
  # with OLLAMA_BIND=100.x.y.z:11434. Existing units that already set OLLAMA_HOST are left alone.
  _bind=${OLLAMA_BIND:-127.0.0.1:11434}
  case "$_bind" in
    *[!0-9.:]*|"") die "OLLAMA_BIND must look like 127.0.0.1:11434 (got: $_bind)" ;;
  esac
  [ "${_bind%%:*}" = "0.0.0.0" ] && warn "OLLAMA_BIND=0.0.0.0 exposes unauthenticated Ollama on every interface"
  log "install: extract on ${REMOTE_WSL_SSH} (needs sudo password; OLLAMA_HOST=${_bind} if unset)"
  # Interactive TTY for sudo. Preserves OLLAMA_HOST / rewrites context env.
  ssh -t "$REMOTE_WSL_SSH" "OLLAMA_BIND='${_bind}' bash -s" <<'REMOTE'
set -eu
ARCHIVE="$HOME/.cache/ollama-dist/ollama-linux-amd64.tar.zst"
[ -f "$ARCHIVE" ] || { echo "missing $ARCHIVE"; exit 1; }
echo "== stop ollama =="
sudo systemctl stop ollama.service 2>/dev/null || true
echo "== replace /usr/local/lib/ollama (stale truncated tree) =="
sudo rm -rf /usr/local/lib/ollama
sudo mkdir -p /usr/local/lib/ollama /usr/local/bin
echo "== extract (zstd) =="
# Upstream layout: bin/ollama + lib/ollama/...
sudo tar -I zstd -xf "$ARCHIVE" -C /usr/local
sudo chown -R root:root /usr/local/bin/ollama /usr/local/lib/ollama
sudo chmod 755 /usr/local/bin/ollama
test -x /usr/local/lib/ollama/llama-server \
  || test -x /usr/local/lib/ollama/cuda_v12/../llama-server \
  || test -e /usr/local/lib/ollama/llama-server \
  || { echo "ERROR: llama-server still missing after extract"; ls -la /usr/local/lib/ollama | head; exit 1; }
# Prefer finding llama-server anywhere under lib/ollama
if ! find /usr/local/lib/ollama -name llama-server -type f | head -1 | grep -q .; then
  echo "ERROR: llama-server not found under /usr/local/lib/ollama"
  exit 1
fi
echo "== fix unit: OLLAMA_NUM_CTX -> OLLAMA_CONTEXT_LENGTH =="
UNIT=/etc/systemd/system/ollama.service
if [ -f "$UNIT" ]; then
  if grep -q 'OLLAMA_NUM_CTX=' "$UNIT"; then
    sudo sed -i 's/Environment="OLLAMA_NUM_CTX=/Environment="OLLAMA_CONTEXT_LENGTH=/g' "$UNIT"
  fi
  if ! grep -q 'OLLAMA_CONTEXT_LENGTH=' "$UNIT"; then
    # keep existing host bind if present
    :
  fi
  if ! grep -q 'OLLAMA_HOST=' "$UNIT"; then
    sudo sed -i "/\[Service\]/a Environment=\"OLLAMA_HOST=${OLLAMA_BIND}\"" "$UNIT"
  fi
  if ! grep -q 'OLLAMA_CONTEXT_LENGTH=' "$UNIT"; then
    sudo sed -i '/\[Service\]/a Environment="OLLAMA_CONTEXT_LENGTH=65536"' "$UNIT"
  fi
  sudo systemctl daemon-reload
fi
echo "== start ollama =="
sudo systemctl enable --now ollama.service
sleep 2
ollama --version
curl -sS -m 5 http://127.0.0.1:11434/api/version || true
echo
echo "== journal (GPU discovery) =="
journalctl -u ollama -n 30 --no-pager | tail -30
REMOTE
}

verify_remote() {
  log "verify: remote GPU discovery"
  ssh -o BatchMode=yes "$REMOTE_WSL_SSH" 'bash --noprofile --norc -c "
    set -e
    find /usr/local/lib/ollama -name llama-server -type f | head -3
    test -x /usr/local/bin/ollama
    curl -sS -m 5 http://127.0.0.1:11434/api/version
    echo
    journalctl -u ollama -n 50 --no-pager | grep -E \"inference compute|total_vram|cuda|CUDA|library=\" | tail -20
  "' || warn "verify warnings — check journalctl -u ollama on WSL"
}

# --- main ---
if [ "${SKIP_FETCH:-0}" != 1 ]; then
  fetch_archive
else
  log "SKIP_FETCH=1 — using ${ARCHIVE_PATH}"
fi

validate_archive

if [ "${SKIP_PUSH:-0}" != 1 ]; then
  push_archive
else
  log "SKIP_PUSH=1"
fi

if [ "${SKIP_INSTALL:-0}" != 1 ]; then
  install_remote
  verify_remote
else
  log "SKIP_INSTALL=1 — archive on WSL at ~/.cache/ollama-dist/${ARCHIVE_NAME}"
  log "  next: ssh -t ${REMOTE_WSL_SSH}  then run extract manually or re-run without SKIP_INSTALL"
fi

log "done."
log "Pull a model on WSL:  ssh wsl 'ollama pull llama3.2:3b'   # or newest tags from ollama.com/library"
log "Watch GPU:            ssh wsl 'nvidia-smi'"
