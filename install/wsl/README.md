# WSL host bootstrap (Tailscale SSH + RTX GPU)

Primary path: **Tailscale runs inside WSL**. Omarchy SSHes straight to the WSL Linux user over MagicDNS (e.g. `itti@ittisafur`). Windows OpenSSH / `wsl.exe` RemoteCommand is not required.

End state on WSL: **bash** login shell, **stowed** dotfiles, **tmux** + **LazyVim**, **ble.sh**, token-backed env + **gh**, and **cursor-agent** — reachable day one with `ssh wsl` → `t` → `tdl a`.

## Prerequisites (Windows once)

### 1. Keep the PC awake

Elevated PowerShell:

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change standby-timeout-dc 0
powercfg /change hibernate-timeout-dc 0
powercfg /hibernate off
```

### 2. NVIDIA Windows driver (RTX 3060)

- Install current **Game Ready** or **Studio** driver on Windows.
- Confirm: `nvidia-smi` on Windows shows RTX 3060.
- **Do not** install NVIDIA driver packages inside WSL.

### 3. WSL2 + Ubuntu

```powershell
wsl --install -d Ubuntu
wsl --update
wsl -l -v
```

Expect Ubuntu at version **2**. First launch: create the Linux user (e.g. `itti`).

## On WSL (first bootstrap)

Clone the repo (or receive a sync from Omarchy — see **Sync + apply from Omarchy** below):

```bash
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
```

Install Omarchy’s SSH pubkey (`install/64-remote-wsl.sh` prints this line):

```bash
REMOTE_SSH_PUBKEY='ssh-ed25519 AAAA… undefined@undefined-omarchy' ./install/wsl/bootstrap.sh
```

Or:

```bash
# copy Omarchy ~/.ssh/id_ed25519.pub next to bootstrap.sh, then:
./install/wsl/bootstrap.sh
# or:
./install/wsl/bootstrap.sh /path/to/id_ed25519.pub
```

### What `bootstrap.sh` does

1. Installs/enables `openssh-server`
2. Appends the pubkey to `~/.ssh/authorized_keys` (idempotent)
3. Hints Tailscale install/login (non-blocking; optional `TAILSCALE_AUTHKEY`)
4. Checks `nvidia-smi`
5. Unless `SKIP_DEV_SHELL=1`, runs `install/wsl/dev-shell.sh` (see **Dev shell**)

Tailscale (same account as Omarchy):

```bash
# if missing:
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
# optional MagicDNS hostname: ittisafur
```

## Dev shell (bash + tmux + LazyVim + t/tdl)

`bootstrap.sh` invokes `install/wsl/dev-shell.sh` after SSH/Tailscale/GPU checks. Skip only that step:

```bash
SKIP_DEV_SHELL=1 ./install/wsl/bootstrap.sh
```

`dev-shell.sh` (idempotent):

| Step | Action |
|------|--------|
| apt | `stow`, `build-essential`, `unzip`, `bash-completion`, `make` |
| stow | Packages: **bin**, **bash**, **lazyvim**, **mise**, **tmux** (into `$HOME`) |
| shell | Appends dotfiles source block to `~/.bashrc` → `~/.config/bash/rc` |
| ble.sh | Clone/build into `~/.local/share/blesh` if missing |
| login | `chsh` to **bash** when default was zsh/sh |
| secrets | Comments live `CLOUDFLARE_API_TOKEN` in `~/.zshrc` (token from `~/.tokens/.cf_itti` after push) |
| tokens | If `~/.tokens` exists: `install_tokens` → `~/.config/bash/exports.sh` |
| gh | `gh auth login --with-token` from `~/.tokens/.github`, then `gh auth setup-git` |
| agent | Installs/updates **cursor-agent** via `https://cursor.com/install` |

Personal bash layer (after stow + new login):

- **`t`** — attach or create tmux session `Work`
- **`tdl <cmd> [cmd2]`** — nvim + vertical splits for agent CLI(s) (must be inside tmux)
- **`a`** — `cursor-agent` (when installed)
- **`ic`** — `tdl c` → opencode (`c` alias when `opencode` exists)
- **`ix`** — `tdl cx` → claude (`cx` alias when `claude` exists)
- **`icx`** — `tdl c cx` → both panes

**Day one workflow (from Omarchy):**

```bash
ssh wsl
t
tdl a          # nvim + cursor-agent
# or: ic       # opencode layout
# or: ix       # claude layout
```

First `nvim` open may pull LazyVim plugins (network).

## Tokens + gh (from Omarchy)

Token files live on Omarchy under `~/.tokens` (e.g. `.github`, `.cf_itti`, `.cf_general`). Push to WSL **before or after** syncing dotfiles; `dev-shell` needs them for `install_tokens` and `gh`.

On Omarchy (from repo root):

```bash
./install/wsl/push-tokens.sh
```

- Streams `~/.tokens` to `wsl:~/.tokens` over SSH (`tar`); **never logs values**
- Hardens Omarchy: dir `700`, files `600`
- Hardens WSL remote: same permissions
- Writes git name/email hints to `~/.tokens/.git_user_*.tmp` on WSL (non-secret)

Override SSH target:

```bash
REMOTE_WSL_SSH=wsl ./install/wsl/push-tokens.sh
```

On WSL, after tokens are present, `dev-shell.sh` (or re-run `bootstrap.sh`):

1. **`install_tokens`** — regenerates `~/.config/bash/exports.sh` from `~/.tokens`
2. **`gh auth login --with-token`** — reads `~/.tokens/.github`
3. **`gh auth setup-git`** — HTTPS git credential helper

Plaintext `export CLOUDFLARE_API_TOKEN=…` lines in `~/.zshrc` are **commented**; Cloudflare env comes from `~/.tokens/.cf_itti` via exports.

## Agent skills (itti-bootstrap + OKF)

Personal skills live in `~/Projects/agent-skills` (`itti-bootstrap`, `okf-open-knowledge-format`). On WSL they are linked into:

- `~/.claude/skills`
- `~/.codex/skills`
- `~/.cursor/skills`
- `~/.hermes/skills`
- `~/.agents/skills`

**On WSL (clone + link):** `dev-shell` runs `install/wsl/agent-skills.sh` (skip with `SKIP_AGENT_SKILLS=1`), which clones/pulls from GitHub then runs `link-skills.sh`.

**From Omarchy (fast local sync):**

```bash
./install/wsl/push-skills.sh
# REMOTE_WSL_SSH=wsl ./install/wsl/push-skills.sh
```

That rsyncs `~/Projects/agent-skills/` (excluding `.git`) and re-runs `link-skills.sh` on WSL.

## Ollama (system service + GPU)

**System** Ollama (`ollama.service`, `OLLAMA_HOST=127.0.0.1:11434` by default; set `OLLAMA_BIND=<tailnet-ip>:11434` to widen) is separate from `/home/itti/ai` (Fable/LiteLLM).

If inference is CPU-only while `nvidia-smi` shows the RTX 3060, the install tree is often **truncated** (empty `cuda_v12`, missing `llama-server` under `/usr/local/lib/ollama`). From Omarchy:

```bash
./install/wsl/push-ollama.sh
# REMOTE_WSL_SSH=wsl ./install/wsl/push-ollama.sh
# re-run to resume: curl -C - against ollama.com/download/ollama-linux-amd64.tar.zst
```

The script fetches the full **~1.5 GiB** `.tar.zst`, rsyncs to WSL, and (with `ssh -t` sudo) replaces `/usr/local/lib/ollama`, fixes **`OLLAMA_CONTEXT_LENGTH=65536`** (not `OLLAMA_NUM_CTX`), and restarts the unit.

After repair, smoke-test on WSL:

```bash
ssh wsl 'ollama pull llama3.2:3b'
ssh wsl 'journalctl -u ollama -n 30 --no-pager | grep -E total_vram'
```

Details: `.notes/knowledge-base/wsl-ollama-gpu.md`.

## Sync + apply from Omarchy

Typical update loop when Omarchy is source of truth:

```bash
# Preferred one-liner (rsync + re-stow wslp/tmux/lazyvim/bash helpers on WSL)
./install/wsl/push-dotfiles.sh
# optional: WITH_TOKENS=1 WITH_SKILLS=1 ./install/wsl/push-dotfiles.sh
# INCLUDE_GIT=1  — sync .git/ too (default excludes .git/ for a light transfer)
# SKIP_REMOTE_STOW=1  — rsync only
```

Advanced (manual rsync + bootstrap):

```bash
rsync -a --delete --exclude .git/ ~/dotfiles/ wsl:dotfiles/
# or keep .git but skip object store:
# rsync -a --exclude '.git/objects' --exclude '.git/objects/pack' ~/dotfiles/ wsl:dotfiles/

./install/wsl/push-tokens.sh
./install/wsl/push-skills.sh

ssh -t wsl 'cd ~/dotfiles && ./install/wsl/bootstrap.sh'
```

Use `SKIP_DEV_SHELL=1` on bootstrap if you only changed SSH/Tailscale and do not want to re-stow.

### Clipboard

| Context | How to paste |
|---------|----------------|
| **Into agent CLI / nested tmux** (preferred) | **`SUPER+ALT+V`** or `wslp` — text → tmux paste-buffer; real image → `Image: ~/clipboard/…` |
| **Plain foot → SSH shell** (may fail in agent TUI) | Ctrl+Shift+V / Shift+Insert |
| **LazyVim on WSL** | `remote_clipboard.lua` (tmux / wl-paste; **never** OSC 52 read/paste) |

`wslp` is an **Omarchy-only** helper (Wayland clipboard → WSL path). It ships in the **bin** stow package and is pushed to WSL via `push-dotfiles.sh` so the repo stays in sync; re-stow on WSL applies **lazyvim** (including `remote_clipboard.lua`).

**Note:** Over **mobile data** (Bangalink), Tailscale **DERP** relay works but is slower than LAN; expect longer rsync and first-time `nvim` sync.

## On Omarchy (SSH config)

```sh
FORCE=1 ./install/main.sh          # includes remote-wsl module
# or just:
. ./install/lib.sh && . ./install/64-remote-wsl.sh && install_remote_wsl

ssh wsl 'whoami; nvidia-smi -L'
```

Defaults in `~/.ssh/config` (marked block): Hosts `wsl` / `win` / `ittisafur`, User `itti`, HostName `ittisafur`. Override with `REMOTE_WSL_HOST` / `REMOTE_WSL_USER`.

## Verify

Clipboard + dotfiles sync (Omarchy):

```bash
command -v wslp && wslp -h 2>&1 | head -1
grep -E 'SUPER \+ ALT \+ V|wslp' ~/.config/hypr/bindings.lua
```

Connectivity and GPU (Omarchy):

```bash
tailscale ping ittisafur
ssh wsl 'whoami; hostname; nvidia-smi -L'
```

Expect user `itti`, hostname/MagicDNS `ittisafur`, GPU **RTX 3060**.

Dev shell + auth (new bash login after bootstrap):

```bash
ssh wsl 'getent passwd "$(whoami)" | awk -F: "{print \$7}"'   # e.g. /usr/bin/bash
ssh wsl 'bash -lc "type t; type tdl"'
ssh wsl 'bash -lc "gh api user -q .login"'                     # after push-tokens + dev-shell
ssh wsl 'ls -l ~/.claude/skills/itti-bootstrap ~/.hermes/skills/itti-bootstrap'
ssh wsl 'nvidia-smi -L'
ssh wsl 'bash -lc "command -v cursor-agent && cursor-agent --version | head -1"'
```

Interactive tmux layout:

```bash
ssh -t wsl 'bash -lc "t; tmux list-panes -s Work | wc -l"'
# after: t → tdl a — expect 3 panes (editor + agent + optional row)
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Permission denied (publickey) | Re-run bootstrap with Omarchy pubkey on **WSL**, check `User` matches `whoami` |
| Connection refused | `sudo service ssh start` or `sudo systemctl enable --now ssh` |
| Tailscale offline | Same account; `sudo tailscale up`; name `ittisafur` |
| No GPU in WSL | Windows driver + `wsl --update` + `wsl --shutdown`; no NVIDIA pkgs in WSL |
| Unreachable overnight | Disable sleep/hibernate (powercfg above) |
| `gh` not authenticated | Run `push-tokens.sh` from Omarchy, then re-run `bootstrap.sh` or `dev-shell.sh` |
| `t`/`tdl` not found | New SSH session; confirm bash login shell and stow: `ls ~/.config/bash/tmux-dev.sh` |
| `tdl`: must start tmux | Run `t` first |
| Tokens missing on WSL | `push-tokens.sh`; ensure `~/.tokens/.github` exists on Omarchy |
