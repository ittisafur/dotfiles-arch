# --- local-ai (Tailscale LiteLLM) ---
export AI_HOST="wsl-ai"
export OPENAI_BASE_URL="https://ittisafur.tailcd6a8f.ts.net/v1"
export OPENAI_API_BASE="$OPENAI_BASE_URL"
export LITELLM_API_BASE="$OPENAI_BASE_URL"

# Convenience: `wsl-ai` runs `ssh wsl-ai` (Host alias in ~/.ssh/config)
wsl-ai() {
  ssh wsl-ai "$@"
}

# Map LiteLLM client alias (or profile name) → host profile to load
_ai_alias_to_profile() {
  local alias="$1"
  case "$alias" in
    coder|agentic|agentic-long|local-active) printf '%s' agentic ;;
    fast|draft) printf '%s' draft ;;
    draft-long) printf '%s' draft-long ;;
    phi) printf '%s' phi ;;
    reason) printf '%s' reason ;;
    brainstorm|thinker) printf '%s' thinker ;;
    thinker-long) printf '%s' thinker-long ;;
    agentic|draft|draft-long|phi|reason|thinker) printf '%s' "$alias" ;;
    *) printf '%s' "$alias" ;;
  esac
}

_ai_active_profile() {
  ssh -o ConnectTimeout=5 "$AI_HOST" \
    'grep ^ACTIVE_PROFILE= /home/itti/ai/.env | cut -d= -f2-' 2>/dev/null
}

ai-key() {
  local key
  key="$(ssh -o ConnectTimeout=5 "$AI_HOST" \
    'grep ^LITELLM_CLIENT_KEY= /home/itti/ai/.env | cut -d= -f2-' 2>/dev/null)" || true
  if [[ -n "$key" ]]; then
    printf '%s' "$key"
    return 0
  fi
  cat "$HOME/.tokens/.litellm" 2>/dev/null
}

ai-env() {
  export OPENAI_API_KEY="$(ai-key)"
  export LITELLM_API_KEY="$OPENAI_API_KEY"
  export LITELLM_CLIENT_KEY="$OPENAI_API_KEY"
  export ANTHROPIC_API_KEY="$OPENAI_API_KEY"
  echo "OPENAI_BASE_URL=$OPENAI_BASE_URL"
  echo "OPENAI_API_KEY set (len=${#OPENAI_API_KEY})"
}

ai-models() {
  [[ -n "$OPENAI_API_KEY" ]] || ai-env
  curl -sfS "$OPENAI_BASE_URL/models" -H "Authorization: Bearer $OPENAI_API_KEY"
}

ai-smoke() {
  local model="${1:-coder}"
  [[ -n "$OPENAI_API_KEY" ]] || ai-env
  curl -sfS "$OPENAI_BASE_URL/chat/completions" \
    -H "Authorization: Bearer $OPENAI_API_KEY" \
    -H "Content-Type: application/json" \
    -d "{\"model\":\"$model\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with exactly: arch-ok\"}],\"max_tokens\":32,\"temperature\":0}"
  echo
}

ai-profile() {
  local name="${1:?usage: ai-profile <alias|agentic|draft|phi|reason|thinker|*-long>}"
  local profile
  profile="$(_ai_alias_to_profile "$name")"
  ssh -t "$AI_HOST" "/home/itti/ai/scripts/switch-profile.sh $profile"
}

ai-active() {
  ssh "$AI_HOST" 'grep -E "^(ACTIVE_PROFILE|ACTIVE_CTX_SIZE|ACTIVE_MODEL_PATH)=" /home/itti/ai/.env'
}

# Ensure host profile matches alias; idempotent if already loaded
ai-use() {
  local alias="${1:?usage: ai-use <coder|fast|brainstorm|draft-long|local-active|...>}"
  local profile active
  profile="$(_ai_alias_to_profile "$alias")"
  active="$(_ai_active_profile)"

  if [[ -z "$active" ]]; then
    echo "warning: could not read ACTIVE_PROFILE (run: ssh-unlock)" >&2
  elif [[ "$active" == "$profile" ]]; then
    echo "already on $profile"
  else
    echo "switching: $active → $profile ..."
    ssh -t "$AI_HOST" "/home/itti/ai/scripts/switch-profile.sh $profile"
  fi

  export AI_LOCAL_MODEL="$alias"
  export AI_LOCAL_PROFILE="$profile"
  echo "Apps → Pi: $alias | OpenCode: litellm/$alias | AnythingLLM: $alias"
}

ai-use-status() {
  echo "AI_LOCAL_MODEL=${AI_LOCAL_MODEL:-unset}"
  echo "AI_LOCAL_PROFILE=${AI_LOCAL_PROFILE:-unset}"
  echo "--- host ---"
  ai-active 2>/dev/null || echo "SSH unavailable (run: ssh-unlock)"
}

ai-pi() {
  ai-use "${1:-coder}"
  ai-env >/dev/null 2>&1
  pi
}

ai-oc() {
  ai-use "${1:-coder}"
  ai-env >/dev/null 2>&1
  opencode
}

# Optional: auto-load key on interactive shells (comment out if you prefer manual ai-env)
# [[ -o interactive ]] && ai-env >/dev/null 2>&1
