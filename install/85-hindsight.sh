# shellcheck shell=sh
# Hindsight is the main agent memory (replaces claude-mem).
#   capture : hindsight-capture (stowed from bin/) runs as a Claude Code SessionEnd hook
#   recall  : Hindsight MCP registered for Claude Code (user scope)
#   stack   : docker stack lives in ~/Works/LevantarLabs/mem/stack/hindsight (cloned by the repos module);
#             the data comes back through `bak` (hindsight-restore-from-bak). Neither is started automatically.

HINDSIGHT_URL_DEFAULT=http://127.0.0.1:8890
HINDSIGHT_BANK_DEFAULT=core-memories-ittisafur

_hindsight_wire_claude_hook() {
  _settings="$HOME/.claude/settings.json"
  mkdir -p "$HOME/.claude"
  [ -f "$_settings" ] || printf '{}\n' >"$_settings"
  python3 - "$_settings" <<'PY' || warn "could not wire the hindsight-capture hook"
import json, sys
p = sys.argv[1]
d = json.load(open(p))
cmd = "hindsight-capture"
hooks = d.setdefault("hooks", {})
# drop any claude-mem hook entries left behind by an old install
for ev, groups in list(hooks.items()):
    keep = []
    for g in groups:
        g["hooks"] = [h for h in g.get("hooks", []) if "claude-mem" not in h.get("command", "") and "thedotmack" not in h.get("command", "")]
        if g["hooks"]:
            keep.append(g)
    if keep:
        hooks[ev] = keep
    else:
        del hooks[ev]
groups = hooks.setdefault("SessionEnd", [])
if not any(h.get("command") == cmd for g in groups for h in g.get("hooks", [])):
    groups.append({"hooks": [{"type": "command", "command": cmd, "timeout": 10}]})
d.get("enabledPlugins", {}).pop("claude-mem@thedotmack", None)
json.dump(d, open(p, "w"), indent=2)
open(p, "a").write("\n")
PY
  log "claude: SessionEnd hook -> hindsight-capture"
}

_hindsight_register_mcp() {
  _key_file="$HOME/.tokens/hindsight/api"
  if [ ! -r "$_key_file" ]; then
    warn "no ~/.tokens/hindsight/api yet — restore tokens, then re-run: ./install/main.sh (MODULES=hindsight)"
    return 0
  fi
  command -v claude >/dev/null 2>&1 || { warn "claude CLI missing — skipping Hindsight MCP"; return 0; }
  if claude mcp list 2>/dev/null | grep -q '^hindsight'; then
    log "hindsight MCP present"
    return 0
  fi
  _key=$(tr -d '\n' <"$_key_file")
  claude mcp add --scope user --transport http hindsight \
    "${HINDSIGHT_URL:-$HINDSIGHT_URL_DEFAULT}/mcp/${HINDSIGHT_BANK:-$HINDSIGHT_BANK_DEFAULT}/" \
    --header "Authorization: Bearer $_key" >/dev/null 2>&1 \
    && log "hindsight MCP registered" || warn "claude mcp add hindsight failed"
}

install_hindsight() {
  need_cmd python3
  export PATH="$HOME/.local/bin:$PATH"
  if ! command -v hindsight-capture >/dev/null 2>&1; then
    warn "hindsight-capture not on PATH (stow bin first)"
    return 1
  fi
  _hindsight_wire_claude_hook
  _hindsight_register_mcp
  _stack="$HOME/Works/LevantarLabs/mem/stack/hindsight"
  if [ -x "$_stack/up.sh" ]; then
    log "hindsight stack: $_stack/up.sh   then: hindsight-restore-from-bak  (data comes from the bak learnings snapshot)"
  else
    warn "hindsight stack repo not cloned yet (repos module): ~/Works/LevantarLabs/mem"
  fi
}
