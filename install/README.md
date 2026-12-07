# Omarchy bootstrap installer

One script for a cold machine:

```sh
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
FORCE=1 ./install/main.sh
./install/test.sh
```

`FORCE=1` is non-interactive and adds you to the `docker` group (log out/in once).  

### Two tiers: work-ready first

| Tier | How | Modules (in order) |
|------|-----|--------------------|
| 1 | foreground (target ≤ 10 min) | `deps dirs dotfiles tokens bash git backup restore-work repos mise-core docker postgres mysql` |
| 2 | detached `systemd-run --user --unit=dotfiles-tier2-<ts>` | `hypr bar apps trackers tailscale remote-wsl passwords devtools jupyter nvim gcloud bengali cursor-agent hermes claude-plugins claude-skills agent-skills hindsight adopt-git repos-extra restore-rest project-deps first-backup virt boot-agent` |

```sh
./install/main.sh --list                 # print both tiers (SKIP/ONLY applied), run nothing
TIER=all FORCE=1 ./install/main.sh       # everything in the foreground (golden-VM timing test)
TIER=1 ./install/main.sh                 # tier 1 only        TIER=2 ./install/main.sh   tier 2 only (foreground)
ONLY="repos project-deps" ./install/main.sh   # just these modules; SKIP="…" still works and wins over ONLY
curl -fsSL https://boot.ittisafur.com | TIER=all sh   # one-click, all foreground
```

- Tier 2 logs to `~/.local/state/dotfiles/tier2-<ts>.log`, keeps `~/.local/state/dotfiles/tier2.status`
  (`state=running|done|failed`, plus `project_deps_failed=<list>`), runs the full `install/test.sh` at the end and sends a `notify-send` with the
  result and the re-login checklist: `gcloud auth login` (once per account), `aws sso login`, `vercel login`, `railway login`,
  `firebase login`, `docker login`, `sudo tailscale up`, `bw login`, log out/in once (docker group).
  Follow it with `tail -f` on the log or `journalctl --user -u dotfiles-tier2-<ts>`.
- The temporary passwordless-sudo rule (FORCE=1) is handed over to the tier-2 unit and removed when it ends
  (plus an `ExecStopPost` safety net). A second `ExecStopPost` (`install/tier2-stoppost.sh`) marks
  `state=failed (unit <result>)` and sends a critical notification if the unit dies before finishing. Without
  passwordless sudo (checked with `sudo -n -k true`, so a cached tty timestamp does not count) or without a
  systemd user manager, tier 2 runs in the foreground right after tier 1. Tier 1 ends with
  `tier 1 complete — tier 2 running in <unit>, log: <path>`.
- Every module logs `time: <module> start HH:MM:SS` / `time: <module> end HH:MM:SS <n>s rc=<rc>` and each tier
  `time: tier <n> total <n>s`: `grep '^time:' ~/.local/state/dotfiles/bootstrap-*.log`.
- `install/test.sh` checks only tier 1 while tier 2 is still running (`TEST_TIER=all` forces the full suite).
`dirs` seeds `~/.env` with local DB defaults (`undefined` / `password`) if those keys are missing.

After bootstrap, `test.sh` checks MySQL **9.7.x**, Postgres **18.x**, `db-smoke` CRUD, gcp-scripts, and jupyter.

### Remote WSL GPU (`ittisafur` / user `itti`)

Omarchy module `remote-wsl` writes `~/.ssh/config` Hosts `wsl`/`win`/`ittisafur` and ensures an ed25519 key. On the Windows PC, run Tailscale **inside WSL** and:

```sh
REMOTE_SSH_PUBKEY='ssh-ed25519 …' ./install/wsl/bootstrap.sh
```

See [`install/wsl/README.md`](wsl/README.md). Verify: `ssh wsl 'whoami; nvidia-smi -L'`.

### Manual once (cannot automate)
- `gcloud auth login` for each Google account (see gcloud section)
- Docker group membership after first FORCE install

```sh
SKIP="apps bengali" ./install/main.sh
FORCE=1 SKIP="apps" ./install/main.sh
FORCE_DB_RESET=1 …   # wipe Postgres/MySQL volumes (destructive)
```

## One-click on a new machine

```sh
curl -fsSL https://boot.ittisafur.com | sh
```

Asks for the sudo password, then an authenticator code (6-digit TOTP; env `BOOT_OTP`, 3 tries, locked for an hour after 10 wrong codes), then the secrets-bundle passphrase, restores `~/.tokens`, `~/.env`, the SSH keys and the private overlay (`~/.config/dotfiles/private`, see below),
clones this repo with the GitHub token from the bundle, then runs `FORCE=1 ./install/main.sh` and `./install/test.sh`.
Publish from a trusted machine with `secrets-export` (age-encrypted, passphrase only protects it; convention: the passphrase is the value in `~/.tokens/.vm`, used unattended via `--passphrase-file`; `secrets-export --check` reports a stale bundle; `BOOT_PASSPHRASE_FILE` lets rig runs import unattended; use 6+ random words).
`bootstrap.sh` itself is compiled into the boot Worker ([ittisafur/boot](https://github.com/ittisafur/boot), `apps/installer/bootstrap.sh`), so the bearer cannot replace it. After editing and committing it, run `boot-publish` (syncs it into the boot repo, runs `wrangler deploy`, re-downloads and compares sha256; then commit the synced copy in the boot repo); `boot-publish --check` tells whether the served script matches this repo. Locked out of OTP codes? `boot-otp-unlock` (full bearer) clears the locks.
Worker source: [github.com/ittisafur/boot](https://github.com/ittisafur/boot), cloned to `~/Works/LevantarLabs/boot` by `repos`.
Run `boot-otp-setup` once yourself (QR for the authenticator, seed to your password manager, stores `TOTP_SECRET` in the worker); on trusted machines `~/.tokens/.boot` is sent as a bearer instead of a code, which is also the recovery if the phone is lost. It also makes 10 single-use backup phrases (type one instead of the code at the prompt; refresh with `boot-otp-setup --codes-only`).

With `FORCE=1` (or `SUDO_NOPASSWD=1`) `main.sh` installs a **temporary** passwordless-sudo rule for the run and removes it on exit
(a watchdog removes it even if the run is killed). `SUDO_NOPASSWD=0` opts out. Each module runs isolated; the run ends with an
ok/skip/failed summary, exits non-zero if anything failed, and logs to `~/.local/state/dotfiles/bootstrap-<ts>.log`
(tier 2: `tier2-<ts>.log`). The `backup` module no longer restores anything itself: `restore-work` / `restore-rest` do.

## Backups (`bak`, restic)

`bak run learnings|works` snapshots `.notes` dirs, Hindsight/mem0 dumps, Claude memory/plans (hourly) and `~/Works` + `~/Projects` + `~/Documents`
without dependency dirs (daily). Local-first, then `bak push` copies to R2 in the background; see `bak --help`, modules `repos`/`backup`.
`~/.local/bin/bak` is a shim: it runs the Rust bak at `~/.local/libexec/bak/bak` when installed, else the bash `bak-sh`. Module `backup` installs the
prebuilt Rust bak pinned in `install/bak-release.env` (version + sha256; parsed, never sourced; empty = nothing pinned, skipped; `BAK_PREBUILT=0` opts out).
To pin a release (boot tag `agent-vX.Y.Z`): fill the three values from its `SHA256SUMS` as described in that file, run `./install/test.sh`, commit.
Two more sets: `browsers` (Chrome/Chromium/Brave/Vivaldi/Edge/Firefox profiles + `~/.local/share/keyrings`, caches excluded via `restic/.config/backup/excludes-browsers.txt`, about 1.6 GiB) is only copied while no browser is running (`bak run browsers` says "skipped" otherwise); `tabs` (hourly, works while browsers are open) saves every profile's open tabs/windows (`Sessions`, Firefox `sessionstore-backups`) and is laid back over the profiles on restore; `media` (`~/Pictures`, `~/Videos`: screenshots and screen recordings) is daily and pushed last. A fresh machine restores both in the background (`bak adopt browsers|media`); an existing profile/keyring is moved aside as `*.pre-adopt.<ts>`, never deleted. Logins and passwords decrypt only if the new machine's login password matches the old one (or after unlocking the restored keyring once); log out and back in after the restore.
Additional weekly/daily sets cover database dumps (`databases`, daily; default 800 MiB warning and skipped in VMs), selected Downloads files (`downloads`, weekly; review with `bak downloads-candidates`, then `bak downloads-accept`; 100 MiB per-file and 1500 MiB total caps), and small loose files (`home`, weekly; 300 MiB warning). The Downloads include rules live in `restic/.config/backup/downloads.include`. Restore with `bak adopt databases|downloads|home`; database dumps are retained under bak state and loaded only by tier 2 when containers are running.
Agent state in `learnings` (Hermes, Codex, small Cursor files, `~/.claude.json`) never includes credentials: the excludes are scoped to those agent homes (`.codex/auth.json`, `.hermes/.env*`, `.claude/.credentials.json`, anything `*auth*`/`*token*`/`*credential*` there), not global, so project dirs such as `src/auth/` stay in `works`. Live SQLite files are staged as consistent `.backup` copies. `bak db-load [--dry-run]` restores dumps only into a database that is missing or verifiably empty (never drops anything; skips on any failed check). A manifest of third-party `npx skills` (from its lock file, names + sources) is written with `learnings` and `89-agent-skills` reinstalls the missing ones (`AGENT_SKILLS_NPX=0` skips). The restored `~/.claude.json` only contributes missing `mcpServers` entries (merge, `.pre-merge` copy kept). Settings: `BAK_DB_MAX_MB`, `BAK_HOME_MAX_MB`, `BAK_DB_IN_VM`, `BAK_STALE_DATABASES` (36 h), `BAK_STALE_WEEKLY` (9 d), `AGENT_SKILLS_TIMEOUT`, `AGENT_SKILLS_MANIFEST`.
Inside a VM the push timer is not enabled (so a test VM never writes to your real bucket); set `BACKUP_PUSH_IN_VM=1` to override, or `BACKUP_NO_SYSTEMD=1` to skip all timers.
`sync-shutdown` (Omarchy menu Shutdown/Reboot) does a quick change scan (`bak changed`), snapshots only dirty tags, then pushes only when the pending upload estimate (`bak pending-bytes`) is at most `BAK_PUSH_DEFER_BYTES` (default 800 MiB). Larger uploads are deferred to `bak-push.timer` so shutdown never hangs. Direct `systemctl poweroff` gets a bounded best-effort push via `bak-shutdown-push.service` (`bak shutdown-push`, ~90 s, same defer rule)—not a logind delay inhibitor.

### Tracing sync-shutdown (for you or an agent / Claude Code)

Every real or test run **appends** to a durable file (survives reboot). Prefer this over the terminal — the menu path detaches via `systemd-run`, so the terminal may show nothing.

| What | Path / command |
|------|----------------|
| Primary log (status + full `bak run`/`bak push` output) | `~/.local/state/bak/sync-shutdown.log` |
| ExecStop / direct poweroff path | `~/.local/state/bak/shutdown-push.log` |
| Last run only | `tail -n 120 ~/.local/state/bak/sync-shutdown.log` |
| Grep one boot | `grep -E 'sync-shutdown|deferring|finished rc=' ~/.local/state/bak/sync-shutdown.log \| tail -n 80` |
| Transient unit journal (optional) | `journalctl --user -u 'sync-shutdown-*' -b --no-pager` |
| ExecStop journal | `journalctl --user -u bak-shutdown-push -b -1 --no-pager` |

**Agent / Claude Code recipe** (copy-paste):

```sh
# 1) Did the last shutdown sync, skip, or defer?
tail -n 120 ~/.local/state/bak/sync-shutdown.log

# 2) Look for the last separator banner + defer/push outcome
grep -n '======== sync-shutdown\|deferring push\|nothing to sync\|finished rc=\|powering off' \
  ~/.local/state/bak/sync-shutdown.log | tail -n 40

# 3) If the menu path was used, also check the user journal for the transient unit
journalctl --user -u 'sync-shutdown-*' -b --no-pager | tail -n 80

# 4) Direct poweroff / session-stop safety net
tail -n 80 ~/.local/state/bak/shutdown-push.log
```

Test without powering off: `SYNC_SHUTDOWN_SYNC_ONLY=1 sync-shutdown` (still writes the same log file). Dry print-only: `SYNC_SHUTDOWN_DRY=1 sync-shutdown`.
After every `bak push` (and on demand with `bak report`, `--dry-run` prints the JSON without sending) `bak` best-effort POSTs a status report (host, last push, per-set last run/exit code) to `https://boot.ittisafur.com/sync/status` with the `~/.tokens/.boot` bearer token (via curl stdin, only to that host, 10 s max). It never fails or slows the push: errors are one warning line, a missing token is silent, and it is skipped inside a VM unless `BAK_STATUS_IN_VM=1`.
Nothing runs until `~/.tokens` has `restic_password`, `restic_repository`, `r2_access_key_id`, `r2_secret_access_key`.

## Test rig (`install/vm/`)

`install/vm/run.sh` (Docker, ~6 min) and `install/vm/test-run.sh` (qemu/KVM VM with systemd, no sudo) run the installer against the
working tree with dummy tokens. See `install/vm/README.md` for limits (no Hyprland/AUR/real `omarchy` CLI) and the real-ISO golden-image path.
Module `virt` sets up libvirt/qemu on the host.

## Modules

| SKIP name | What it does |
|-----------|--------------|
| `deps` | Install `stow` |
| `dirs` | Create `~/Works`, `~/Projects`, `~/.env` (+ DB defaults), `~/.tokens`, … |
| `dotfiles` | Stow `bin bash lazyvim mise tmux omarchy hyprland gcp-scripts mpv git-hooks` (an existing real `~/.config/mpv/mpv.conf` is backed up first) |
| `git` | Stow `git` (`~/.config/git/dotfiles.gitconfig`: identity, pull/push defaults) and `[include]` it from `~/.config/git/config` (Omarchy's file stays); `gh auth setup-git` when gh is logged in; installs git-lfs and its user filter in tier 1 (the stowed global hooks need it for every push) |
| `mise-core` | `mise install node pnpm python uv go` only (`MISE_CORE_TOOLS`); the rest comes with `devtools` |
| `docker` | Docker + compose/buildx, `docker.service`, docker group (FORCE=1); `devtools` repeats it idempotently |
| `repos` / `repos-extra` | Clone missing repos from `install/repos.tsv` plus the private overlay's `repos.tsv` rows (columns: path, URL, class). `repos` (tier 1) = `work` + `own`; `repos-extra` (tier 2) = `fork` + `ref` (third-party). `REPOS_CLASSES` overrides; `REPOS_FILE` replaces the whole list |
| `restore-work` | With `BACKUP_ADOPT=1` (bootstrap.sh): `bak adopt learnings`, then `bak adopt works` in the foreground (`.env` files, non-git work dirs, unpushed git state; clones fully pushed repos itself). Runs before `repos` (which then skips every dir that already has `.git`). Third-party clones (repos.tsv `fork`/`ref`, `Works/OSS/*`) are deferred with `BAK_ADOPT_GIT_DEFER` (override it to change the globs). Any failure fails the module. `RESTORE_WORKS_BACKGROUND=1` backgrounds works |
| `adopt-git` | Tier 2: `bak adopt-git` clones the repos `restore-work` deferred (idempotent) |
| `restore-rest` | With `BACKUP_ADOPT=1`: `bak adopt browsers`, `media`, `downloads`, `home`, and `databases` in the background; staged DB dumps are loaded when containers are up |
| `project-deps` | Every dir under `~/Works` `~/Projects` with a lockfile: pnpm/bun/yarn/npm, `uv sync`, `poetry install`, `cargo fetch`, `go mod download`, `composer install`; per-project timeout (`PROJECT_DEPS_TIMEOUT`, 600 s) and log in `~/.local/state/dotfiles/project-deps/`; skips a project when its success stamp (`project-deps/stamps/`, lockfile sha256, written only after a clean install) matches and the dep dir exists, and skips third-party clones (`PROJECT_DEPS_ALL=1`); project-local `mise install` output goes to the same log; a real failure fails the module (`failed=<path: reason; …>` in the tier-2 status/notification), while a project's own problem (lockfile older than `package.json`, pnpm build scripts not approved, a global mise tool failing with the project's tools present) is listed as `attention=` and does not; pnpm runs via `mise exec pnpm@<major>` when `engines.pnpm` excludes the installed major |
| `first-backup` | Tier 2, after `project-deps`: with `BACKUP_ADOPT=1` and a restic password, runs the LOCAL `bak run` for learnings works history media browsers tabs once so a new PC has snapshots at once instead of after the daily timers. Never pushes (the 15-min `bak-push.timer` does). Skipped (logged, rc 0) with `BACKUP_NO_SYSTEMD`, when `FIRST_BACKUP_IN_VM=0` inside a VM, for a tag that already ran locally, or whose adopt is still running; in VMs it runs local backups only (snapshots carry the `vm` tag). A browser being open is skipped by bak. `FIRST_BACKUP_TIMEOUT` (900 s per tag), `FIRST_BACKUP_TAGS`. A failure only warns |
| `hypr` | Wire `hypr.personal`, reload Hyprland |
| `bar` | Quickshell bar scripts + `omarchy restart shell` |
| `tokens` | `~/.tokens` + bash `exports.sh` (gitignored) |
| `apps` | Beekeeper, WARP, Mailspring, Slack, Postman, aws/gcloud, cloudflared, webapps; writes the unstowed per-machine `~/.config/mpv/gpu.conf` (`hwdec` from the GPU vendor: AMD/Intel `vaapi`, NVIDIA `nvdec` if the module is loaded else `vaapi`, otherwise `no`) and installs `libva-utils` for vaapi; plus browsers (google-chrome, brave-bin, firefox), cursor-bin, signal-desktop, obs-studio, kdenlive, xournalpp, spotify, voxtype (stow package `voxtype/`: unit + config, whisper model, `voxtype.service` enabled; keep it OUT of STOW_PACKAGES), grok-bot, owe + owe-lockfeed (`owed.service` enabled) |
| `trackers` | AUR: `electron36-bin` (prebuilt) + Upwork + upwork-wayland + TopTracker |
| `tailscale` | Package + `tailscaled` + operator + Taildrop receive + bar plugin + admin webapp (login non-blocking; optional `TAILSCALE_AUTHKEY`) |
| `remote-wsl` | Client ed25519 key + `~/.ssh/config` Hosts `wsl`/`win`/`ittisafur` (User `itti`; override `REMOTE_WSL_HOST` / `REMOTE_WSL_USER`). WSL host setup: `install/wsl/` |
| `passwords` | Bitwarden + 1Password (GUI and CLI) |
| `devtools` | Docker, OpenJDK, Rust, Go, lazygit, lazydocker, **foot**, wget, **minikube**; plus git-lfs, clang, llvm, just, speedtest-cli, a one-line warning when gke-gcloud-auth-plugin is missing (no longer on the AUR; copy the binary from a machine that has it), uv tools browser-use and git-filter-repo, `sshd.service` enabled key-only (drop-in `10-dotfiles-hardening.conf`: no passwords, no root login, written before enabling; `DEVTOOLS_SSHD=0` skips) |
| `jupyter` | Shared molten-venv (pynvim/jupytext/jupyterlab) + `~/.local/bin/jupyter` (+ `pip` shim for Lazy builds) |
| `nvim` | Headless `Lazy! sync` + Mason `ensure_installed` so the first GUI open is quiet |
| `gcloud` | One named gcloud configuration per row of `install/gcloud-accounts.tsv` and the overlay's `gcloud-accounts.tsv`; prints one `gcloud auth login` per account |
| `bash` | Personal bash layer in `~/.bashrc` |
| `bengali` | OpenBangla + fcitx5; `im-toggle` / `SUPER+SHIFT+I` |
| `hindsight` | Hindsight agent memory: `hindsight-capture` SessionEnd hook + MCP (stack from the mem repo, data via `bak`) |
| `hermes` | Hermes Desktop + CLI (GUI); Omarchy CLI default stays **cursor-agent** unless `HERMES_DEFAULT=1` |
| `claude-plugins` | Official Claude plugins (commit-commands / feature-dev / …) |
| `claude-skills` | Anthropic skill packs (document / example / claude-api) |
| `agent-skills` | Cross-link Omarchy + Cursor skills into Claude/Hermes/Codex |
| `postgres` | Docker Postgres **18.6** (latest supported major); creds from `~/.env` |
| `mysql` | Docker MySQL **9.7.4** LTS; creds from `~/.env` (`undefined` = full admin) |
| `boot-agent` | Builds `apps/agent` of the boot repo (cloned by `repos`) with `cargo build --release --locked` and installs `~/.local/bin/boot-agent` (used by `bak push`) and the Rust `bak` into `~/.local/libexec/bak/bak` (run by the `~/.local/bin/bak` shim; `BOOT_INSTALL_BAK_RS=0` skips it). Rebuilds only when sources are newer. Without the repo or without cargo (or with `BOOT_AGENT_PREBUILT=1`) it installs the prebuilt release pinned in `install/bak-release.env` instead (sha256 + `--version` checked); with nothing pinned it skips with a warning as before; never fails the run. Env: `BOOT_REPO`, `BOOT_AGENT_PREFIX`, `BOOT_AGENT_NO_PKG=1`, `BOOT_AGENT_PREBUILT=1`, `BOOT_INSTALL_BAK_RS`, `BAK_RS_PREFIX`. Keys come from `~/.tokens`, never generated here |

## Agents

| Role | Tool |
|------|------|
| CLI default (`omarchy agent` / `agent`) | **cursor-agent** |
| GUI | **Hermes** (`hermes-desktop` / `SUPER+SHIFT+H` / `hermes-ui`) |

Force Hermes as Omarchy default only with `HERMES_DEFAULT=1`.

## Kubernetes

```sh
# Local playground
minikube start --driver=docker   # alias: mk
kubectl get nodes

# GKE: a gcloud-accounts.tsv row with a cluster column fetches kubectl credentials on switch
gcloud-use <config>              # or the alias gcloud-<config>
kubectl get pods -A
```

## Jupyter (nvim + browser)

Shared venv: `~/.local/share/nvim/molten-venv`. Open `.ipynb` → `,jj` → `,jr`; browser: `jupyter lab`.

## gcloud accounts

Configurations are table rows, not scripts: `install/gcloud-accounts.tsv` (tracked: the personal account) and the private
overlay's `gcloud-accounts.tsv` (work/client accounts). Columns, tab-separated, `-` for empty:

| config | account | project | region | zone | cluster | options |
|--------|---------|---------|--------|------|---------|---------|
| `personal` | `ittisafur@gmail.com` | `ittisafurdotcom` | `-` | `-` | `-` | `-` |
| `client-staging` (overlay) | `you@client.example` | `<project-id>` | `-` | `us-central1-a` | `<cluster-name>` | `-` |

The `gcloud` module creates every configuration. `gcloud-use NAME` (`gcp-scripts/.local/bin/gcp/gcloud-use.sh`, sourced) or
the generated alias `gcloud-<NAME>` activates it and re-applies project/region/zone. With a `cluster` column it probes the access
token, runs `gcloud auth login <account>` when the probe fails, then fetches kubectl credentials. With the `adc` option it sets
the ADC quota project and exports `GOOGLE_CLOUD_PROJECT`. One-time auth: `gcloud auth login <email>` per distinct account
(the module prints the list).

**Laptop hang fix:** bootstrap sets `core/check_gce_metadata=false`, and the bash rc and `gcloud-use.sh` export
`CLOUDSDK_CORE_CHECK_GCE_METADATA=false`, so gcloud does not stall for about 2 minutes on `metadata.google.internal` DNS.
`gcloud-use` keeps the auth probe's stderr visible, so reauth prompts are not hidden.

## Private overlay (`~/.config/dotfiles/private`, never in git)

Client-specific data lives outside the repo in `${XDG_CONFIG_HOME:-~/.config}/dotfiles/private/` (dir 700, files 600).
Tracked code reads each file when it exists and silently skips it otherwise; the formats, with placeholder values, are in
[`private.example/`](../private.example/).

| File | Read by | Content |
|------|---------|---------|
| `repos.tsv` | `92-repos.sh`, `test.sh` | extra manifest rows (client repos), appended to `install/repos.tsv` |
| `gcloud-accounts.tsv` | `67-gcloud.sh`, `gcloud-use.sh`, bash `aliases.sh` | work/client gcloud configurations |
| `aliases.sh` | bash `rc` (after the tracked aliases), legacy zsh `gcp.zsh` | client project shortcuts |
| `bak-excludes.txt` | `bak` (after `excludes.txt`, every set but browsers), `vm/clone-parity.sh` | restic exclude patterns for client checkouts |
| `bin/` | nobody (run by path) | client-only scripts that should not be published |

`secrets-export` bundles the whole directory and `secrets-import` / `bootstrap.sh` restore it (dirs 700, files without
group/other bits, executables kept), so a new machine gets it with the rest of the secrets. `install/wsl/push-tokens.sh` copies it
to WSL with `~/.tokens`. After editing the overlay, run `secrets-export` again (`secrets-export --check` and `bak status` report
the bundle as stale until you do).

## Local DB (CLI + Beekeeper)

| | MySQL | Postgres |
|---|---|---|
| Image | `mysql:9.7.4` (`mysql97`) | `postgres:18.6` (`postgres18`) |
| Host | `127.0.0.1` (not `localhost`) | `127.0.0.1` |
| Port | `3306` | `5432` |
| User / password | from `~/.env` | from `~/.env` |
| SSL | off | prefer off |

Postgres has no “LTS” brand — each major is supported ~5 years; **18.6** is the current latest supported major. MySQL **9.7** is the LTS line (local pin 9.7.4; Cloud SQL may be 9.7.2).

```sh
~/dotfiles/devtools/db-smoke.sh
```

Agent modules:

- [`84-cursor-agent.sh`](84-cursor-agent.sh) — Linux Ctrl+V image-paste patch for cursor-agent TUI
- [`85-hindsight.sh`](85-hindsight.sh) — Hindsight capture hook + MCP
- [`86-hermes.sh`](86-hermes.sh) — Hermes full setup
- [`87-claude-plugins.sh`](87-claude-plugins.sh) — Claude Code plugins
- [`88-claude-skills.sh`](88-claude-skills.sh) — Anthropic skill packs
- [`89-agent-skills.sh`](89-agent-skills.sh) — skill symlinks across agents

After `agent update` / `cursor-agent update`, re-run: `cursor-agent-clipboard-patch`

## Secrets (never in git)

1. Fill **`~/.env`** (`KEY=value`) — created/seeded by `dirs`, mode 600.
2. Or use **`token-set <name>`** → `~/.tokens/.<name>`.
3. Client names, accounts and project IDs go in the private overlay (above).
4. Repo only has [`.env.example`](../.env.example) and [`private.example/`](../private.example/).

Cloudflare API tokens (not WARP):

| token-set name | Env var | Use |
|----------------|---------|-----|
| `cf_itti` | `CLOUDFLARE_API_TOKEN` | Superadmin / wrangler & CF API |
| `cf_general` | `CLOUDFLARE_API_TOKEN_GENERAL` | Developer / lower privilege |

## Weather °C / °F

```sh
weather-unit-toggle
```
