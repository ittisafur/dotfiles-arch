# ============================================================================
# GPU Server Configuration (WSL via Tailscale)
# ============================================================================

# Tailscale Network
export WSL_TAILSCALE_IP="100.71.112.13"
export ARCH_TAILSCALE_IP="100.97.95.37"
export WSL_TAILSCALE_HOST="ittisafur.tailcd6a8f.ts.net"

# Primary AI Development Endpoints (Tailscale - secure remote access)
export OLLAMA_GPU_HOST="http://${WSL_TAILSCALE_IP}:11434"
export OPENCLAW_GPU_HOST="https://${WSL_TAILSCALE_HOST}"
export OPENCLAW_TOKEN="20f171e8d5cd1de512101149932620c16cf3c6e860b64833"

# Local network fallback
export WSL_LOCAL_IP="192.168.0.218"
export ARCH_LOCAL_IP="192.168.0.156"

# ============================================================================
# AI Development Environment Variables
# ============================================================================

# OpenAI-compatible endpoint (for libraries that support OpenAI API)
export OPENAI_API_BASE="${OLLAMA_GPU_HOST}/v1"
export OPENAI_API_KEY="ollama"

# Ollama performance tuning
export OLLAMA_NUM_PARALLEL=2
export OLLAMA_MAX_LOADED_MODELS=2
export OLLAMA_FLASH_ATTENTION=1

# LangChain / LlamaIndex configuration
export LANGCHAIN_TRACING_V2="false"

# ============================================================================
# Connection Management
# ============================================================================

# Smart host detection (Tailscale first, local fallback)
function gpu-host() {
    if ping -c 1 -W 1 "${WSL_TAILSCALE_IP}" > /dev/null 2>&1; then
        echo "${WSL_TAILSCALE_IP}"
    elif ping -c 1 -W 1 "${WSL_LOCAL_IP}" > /dev/null 2>&1; then
        echo "${WSL_LOCAL_IP}"
    else
        echo "offline"
    fi
}

# ============================================================================
# Ollama GPU Functions
# ============================================================================

function ogpu-status() {
    if curl -s --connect-timeout 2 "${OLLAMA_GPU_HOST}/api/tags" > /dev/null 2>&1; then
        echo "✓ Ollama GPU Online (Tailscale)"
        return 0
    else
        echo "✗ Ollama GPU Offline"
        return 1
    fi
}

function ogpu-on() {
    echo "Connecting to GPU Ollama server..."
    if ogpu-status; then
        export OLLAMA_HOST="${OLLAMA_GPU_HOST}"
        echo "✓ Connected to GPU"
        echo "OLLAMA_HOST=${OLLAMA_HOST}"
        ollama list
    else
        echo "✗ Failed to connect"
        return 1
    fi
}

function ogpu-off() {
    echo "Disconnecting from GPU..."
    unset OLLAMA_HOST
    echo "✓ Disconnected - using local Ollama"
}

function ogpu-check() {
    if [ -z "$OLLAMA_HOST" ]; then
        echo "Using local Ollama (OLLAMA_HOST unset)"
    else
        echo "Connected to: $OLLAMA_HOST"
    fi
}

# ============================================================================
# OpenClaw Functions
# ============================================================================

function oclaw-status() {
    if curl -s --connect-timeout 2 "${OPENCLAW_GPU_HOST}/" > /dev/null 2>&1; then
        echo "✓ OpenClaw Online (Tailscale HTTPS)"
        return 0
    else
        echo "✗ OpenClaw Offline"
        return 1
    fi
}

function oclaw-open() {
    local url="${OPENCLAW_GPU_HOST}/?token=${OPENCLAW_TOKEN}"
    if oclaw-status; then
        echo "Opening OpenClaw dashboard..."
        xdg-open "${url}" 2>/dev/null || \
        firefox "${url}" 2>/dev/null || \
        echo "URL: ${url}"
    else
        echo "✗ OpenClaw is not accessible"
    fi
}

function oclaw-ssh() {
    echo "Connecting to WSL OpenClaw TUI..."
    ssh -t itti@${WSL_TAILSCALE_IP} "openclaw tui"
}

# ============================================================================
# Combined Status & Diagnostics
# ============================================================================

function gpu-status() {
    echo "=== GPU Server Status (Tailscale) ==="
    echo "WSL:  ${WSL_TAILSCALE_IP} (${WSL_TAILSCALE_HOST})"
    echo "Arch: ${ARCH_TAILSCALE_IP}"
    echo ""
    ogpu-status
    oclaw-status
    echo ""
    echo "Current OLLAMA_HOST: ${OLLAMA_HOST:-<not set - using local>}"
    echo ""
    echo "Endpoints:"
    echo "  Ollama:   ${OLLAMA_GPU_HOST}"
    echo "  OpenClaw: ${OPENCLAW_GPU_HOST}"
}

function gpu-diag() {
    echo "=== Tailscale Network Diagnostics ==="
    echo ""
    
    echo "1. Tailscale Status:"
    tailscale status
    echo ""
    
    echo "2. Ping WSL via Tailscale (${WSL_TAILSCALE_IP}):"
    ping -c 2 ${WSL_TAILSCALE_IP}
    echo ""
    
    echo "3. Port Tests via Tailscale:"
    echo "SSH (22):"
    nc -zv -w 2 ${WSL_TAILSCALE_IP} 22 2>&1 | grep -E "succeeded|open|Connection"
    echo "Ollama (11434):"
    nc -zv -w 2 ${WSL_TAILSCALE_IP} 11434 2>&1 | grep -E "succeeded|open|Connection"
    echo ""
    
    echo "4. Service Health:"
    echo "Ollama API:"
    curl -s --connect-timeout 2 "${OLLAMA_GPU_HOST}/api/tags" > /dev/null 2>&1 && \
        echo "  ✓ Responding" || echo "  ✗ Not responding"
    echo "OpenClaw HTTPS:"
    curl -s --connect-timeout 2 "${OPENCLAW_GPU_HOST}/" > /dev/null 2>&1 && \
        echo "  ✓ Responding" || echo "  ✗ Not responding"
    echo ""
    
    echo "5. Access URLs:"
    echo "  Ollama:   ${OLLAMA_GPU_HOST}"
    echo "  OpenClaw: ${OPENCLAW_GPU_HOST}/?token=${OPENCLAW_TOKEN}"
}

# ============================================================================
# AI Development Helpers
# ============================================================================

# Test Ollama connection with a simple generation
function ollama-test() {
    echo "Testing Ollama connection..."
    curl -s "${OLLAMA_GPU_HOST}/api/generate" -d '{
        "model": "qwen2.5:14b",
        "prompt": "Say hello in one word",
        "stream": false
    }' | jq -r '.response'
}

# List all models on GPU server
function ollama-list-remote() {
    echo "Models on GPU server:"
    curl -s "${OLLAMA_GPU_HOST}/api/tags" | jq -r '.models[] | "\(.name) (\(.size / 1024 / 1024 / 1024 | floor)GB)"'
}

# Check what's currently running on GPU
function ollama-ps-remote() {
    echo "Currently running on GPU server:"
    curl -s "${OLLAMA_GPU_HOST}/api/ps" | jq
}

# Quick model benchmark
function ollama-benchmark() {
    local model="${1:-qwen2.5:14b}"
    echo "Benchmarking ${model} on GPU server..."
    time curl -s "${OLLAMA_GPU_HOST}/api/generate" -d "{
        \"model\": \"${model}\",
        \"prompt\": \"Write a haiku about coding\",
        \"stream\": false
    }" | jq -r '.response'
}

# ============================================================================
# Tailscale Management
# ============================================================================

function tailscale-fix() {
    echo "Restarting Tailscale..."
    sudo systemctl restart tailscaled
    sleep 2
    tailscale status
}

function tailscale-ssh() {
    echo "SSH to WSL via Tailscale..."
    ssh itti@${WSL_TAILSCALE_IP}
}

# ============================================================================
# Aliases - GPU Server
# ============================================================================

# Status & diagnostics
alias gs='gpu-status'
alias gd='gpu-diag'
alias ogs='ogpu-status'
alias ocs='oclaw-status'

# Ollama management
alias ollama-gpu='OLLAMA_HOST=$OLLAMA_GPU_HOST ollama'
alias ollama-local='OLLAMA_HOST=http://localhost:11434 ollama'
alias ollama-models='ollama list'
alias om='ollama-models'
alias otest='ollama-test'
alias ops='ollama-ps-remote'
alias obench='ollama-benchmark'

# OpenClaw
alias oclaw='oclaw-open'
alias oclaws='oclaw-ssh'

# Tailscale
alias tssh='tailscale-ssh'
alias tfix='tailscale-fix'

# ============================================================================
# Model Shortcuts (will use GPU when ogpu-on is active)
# ============================================================================

alias qwen='ollama run qwen2.5:14b'
alias qwen-7b='ollama run qwen2.5:7b'
alias gpt-oss='ollama run gpt-oss:20b'
alias deepseek='ollama run deepseek-coder-v2:16b'
alias llama='ollama run llama3.1:8b'
alias codellama='ollama run codellama:13b'

# ============================================================================
# Development Workflow Examples
# ============================================================================

# Example: Use GPU Ollama in Python
function ai-dev-setup() {
    cat << 'EOF'
# Python - Using GPU Ollama with OpenAI-compatible API
from openai import OpenAI

client = OpenAI(
    base_url="http://100.71.112.13:11434/v1",
    api_key="ollama"  # Required but unused
)

response = client.chat.completions.create(
    model="qwen2.5:14b",
    messages=[{"role": "user", "content": "Hello!"}]
)
print(response.choices[0].message.content)

# Or use Ollama Python library directly
import ollama

client = ollama.Client(host='http://100.71.112.13:11434')
response = client.chat(model='qwen2.5:14b', messages=[
    {'role': 'user', 'content': 'Why is the sky blue?'}
])
print(response['message']['content'])

# LangChain with remote Ollama
from langchain_community.llms import Ollama

llm = Ollama(
    base_url="http://100.71.112.13:11434",
    model="qwen2.5:14b"
)
response = llm.invoke("Explain quantum computing")
print(response)
EOF
}

# Show environment
function ai-env() {
    echo "=== AI Development Environment ==="
    echo "OLLAMA_HOST:      ${OLLAMA_HOST:-<not set - using local>}"
    echo "OLLAMA_GPU_HOST:  ${OLLAMA_GPU_HOST}"
    echo "OPENAI_API_BASE:  ${OPENAI_API_BASE}"
    echo "OPENCLAW:         ${OPENCLAW_GPU_HOST}"
    echo ""
    echo "Quick start:"
    echo "  ogpu-on              # Connect to GPU Ollama"
    echo "  ollama list          # List models"
    echo "  qwen                 # Start chat with Qwen 14B"
    echo "  ai-dev-setup         # Show Python code examples"
}

# ============================================================================
# Auto-connect to GPU on shell start (optional - comment out if unwanted)
# ============================================================================

# Uncomment to auto-connect to GPU Ollama when shell starts
# ogpu-on > /dev/null 2>&1
