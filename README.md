# dotfiles-arch

Dotfiles plus a POSIX-sh installer that turn a freshly installed [Omarchy](https://omarchy.org) (Arch Linux + Hyprland)
machine into my full workstation with one command: secrets restored from an encrypted bundle, repos cloned, toolchains,
databases, desktop and AI agents installed, work and agent memory restored from backup. After that the same repo keeps the
machine backed up with `bak`, a local-first restic tool that pushes to Cloudflare R2 and reports its status to a small
Cloudflare Worker ([github.com/ittisafur/boot](https://github.com/ittisafur/boot)). The point is that losing a laptop costs
an hour, not a week, and that this is tested end to end in VMs rather than assumed.

## Architecture

```mermaid
flowchart TD
  subgraph new["New machine"]
    A["curl -fsSL https://boot.ittisafur.com | sh"] --> B["install/bootstrap.sh (stage 0)<br/>sudo, age, git, stow, gh"]
    B -- "TOTP code, or bearer on a trusted machine" --> W
    W -- "secrets.age" --> C["age decrypt (passphrase)<br/>member allowlist, no links<br/>~/.tokens ~/.env ~/.ssh + private overlay"]
    C --> D["gh auth, git clone dotfiles"]
    D --> E["install/main.sh"]
    E --> T1["tier 1, foreground: deps dirs dotfiles (stow) tokens bash git<br/>backup restore-work repos mise-core docker postgres mysql"]
    T1 --> T2["tier 2, systemd-run --user: apps, desktop, agents, gcloud,<br/>remaining restores, project-deps, first-backup, boot-agent"]
  end
  subgraph steady["Steady state"]
    S["systemd user timers"] --> R["bak run TAG<br/>local restic repo, never the network"]
    S --> P["bak push, every 15 min<br/>latest snapshot per tag to R2"]
    R -.-> P
    P --> Q["bak report<br/>POST /sync/status"]
  end
  W["boot Worker (Cloudflare)<br/>bundle, TOTP gate, status"]
  Q --> W
  W --> UI["web dashboard<br/>app.boot.ittisafur.com"]
```

## Highlights

**`bak`: local-first backups** ([`bin/.local/bin/bak`](bin/.local/bin/bak), bash)
- Two stages. `bak run <tag>` only writes a local restic repository and never touches the network, so a backup never waits
  on Wi-Fi. `bak push` copies the latest snapshot of each tag to R2 with retry/backoff under a `flock`; it reads the snapshot
  ids before copying and marks only those as pushed, so a snapshot taken during the copy stays pending.
- Nine tags (`learnings works browsers tabs history media databases downloads home`) on their own
  [timers](systemd/.config/systemd/user/), each with its own retention (`keep_for`). Remote maintenance is shaped by R2
  pricing: forget daily, prune weekly with a bounded repack, and a lifecycle rule (`bak r2-setup`) moves data packs to
  Infrequent Access after 90 days.
- `works` drops a repo's `.git` from the snapshot only when its whole history is provably on one validated remote (no stash,
  nothing ahead or `[gone]`, every reachable commit present on the remote); `bak adopt works` re-clones those on a new PC.
- Hindsight agent memory: each new `pg_dump` is restored into a scratch database first and the row counts are taken from
  that restored copy; a dump that does not restore never replaces the previous one. `bak drill` restores `learnings` into a
  scratch dir and checks `.notes` trees, SQLite integrity, the dump's sha256, a second scratch restore with matching row
  counts, and a secret-pattern scan of the portable JSONL export.

**Installer: idempotent, two tiers** ([`install/main.sh`](install/main.sh), [`install/`](install/))
- 38 modules, each run in its own subshell with timing lines. A failure fails that module only (the three critical ones,
  `deps dirs dotfiles`, abort the run); every module checks before it acts, so re-running repairs a machine.
- Tier 1 makes the machine work-ready in the foreground (target under 10 minutes). Tier 2 runs detached as a transient
  `systemd-run --user` unit with an `ExecStopPost` safety net, a status file, a desktop notification and the full test
  suite at the end. Passwordless sudo for the run is a temporary sudoers drop-in removed on exit, with a watchdog for kill -9.

**Test rig and A-to-Z new-PC test** ([`install/vm/`](install/vm/))
- Three tiers: an Arch container with a shim `omarchy` CLI, an Arch cloud image under qemu/KVM with real systemd, and a
  golden VM installed from the real Omarchy ISO with libvirt snapshots.
- [`test-a2z.sh`](install/vm/test-a2z.sh) reverts the golden VM, runs the real one-liner over `ssh -tt` driven by
  [`pty-feed.py`](install/vm/pty-feed.py) (types the passphrase, scrubs it from every log), waits for tier 2, runs
  `install/test.sh` in the guest and [`clone-parity.sh`](install/vm/clone-parity.sh), which diffs host and guest manifests
  (repos, file lists minus backup excludes, secret names, stow links, mise tools, units, packages, databases). The verdict
  ([`a2z-verdict.sh`](install/vm/a2z-verdict.sh)) is PASS only if tier 1 took at most 600 s, tier 2 finished with no failed
  module, no restore failed or got stuck, tests and parity passed, and the guest cannot push to the real bucket.

**Secrets handling** ([`bootstrap.sh`](install/bootstrap.sh), [`secrets-export`](bin/.local/bin/secrets-export),
[`secrets-import`](bin/.local/bin/secrets-import), [`boot-otp-setup`](bin/.local/bin/boot-otp-setup))
- One age (scrypt) bundle, served by the Worker only after a 6-digit TOTP code or a single-use 6-word backup phrase (the
  Worker stores only salted hashes of those). A machine that already holds `~/.tokens/.boot` sends it as a bearer instead,
  and only to `https://boot.ittisafur.com`: https only, no userinfo, port 443, exact host match (`bearer_url_ok`).
- After an accepted code the passphrase must follow within 60 s, three tries. Tar members are checked against an allowlist
  (`bundle_path_ok`, kept identical in both importers; the test fails if they drift), links are refused, nothing is
  extracted through a symlinked target, and modes are forced to 700/600 afterwards (public keys 644).
- Secrets never reach argv or the environment: curl reads auth headers from a stdin config, and age reads the passphrase
  from the terminal or, in unattended rig runs, through fd 3. `secrets-export --check` reports a stale bundle from a
  stamp of names, sizes and mtimes, never contents.

**Hindsight capture hook** ([`bin/.local/bin/hindsight-capture`](bin/.local/bin/hindsight-capture), Python)
- Claude Code `SessionEnd` hook: builds a digest of the prompts and assistant text (tool output dropped), redacts
  API keys, tokens, JWTs, private keys and credentials in URLs, and posts it to a local Hindsight memory bank. It detaches
  at once and always exits 0; when Hindsight is down the payload is spooled and retried on the next run.

## How it's tested

Hermetic regression tests: temp `HOME`, stubbed tools, filesystem restic repos, no network, no sudo.

```sh
for t in install/tests/*.sh; do sh "$t" >/dev/null 2>&1 && echo "pass $t" || echo "FAIL $t"; done
```

| Test | Covers |
|------|--------|
| [`secrets.sh`](install/tests/secrets.sh) | bundle round trip, allowlist, hostile bundles, symlink refusal, modes, passphrase never in output/argv/env |
| [`coverage.sh`](install/tests/coverage.sh) | `bak` databases/downloads/home sets, agent-credential excludes, SQLite staging, private excludes |
| [`restore.sh`](install/tests/restore.sh) | new-PC restore path: VM guard, adopt retries and status, git re-clone failures |
| [`bak-chunker.sh`](install/tests/bak-chunker.sh) | local/remote chunker alignment, push refuses a mismatch |
| [`apps.sh`](install/tests/apps.sh), [`drift.sh`](install/tests/drift.sh) | package lists and idempotency; stow packages reproduce the host's settings |
| [`overlay.sh`](install/tests/overlay.sh) | private overlay readers: repos, gcloud module, `gcloud-use`, generated aliases |
| [`vmrig.sh`](install/tests/vmrig.sh), [`syncstatus.sh`](install/tests/syncstatus.sh) | VM rig logic (A2Z dry run, pty scrubbing, parity, verdict); bar sync status |

On a real machine and in VMs:

```sh
./install/test.sh                 # smoke test of an installed machine (also run at the end of tier 2)
install/vm/run.sh                 # tier 1: Arch container
install/vm/test-run.sh            # tier 2: qemu/KVM cloud image
A2Z_DRY_RUN=1 install/vm/test-a2z.sh   # print the A-to-Z plan; without it: full run on the golden Omarchy VM
```

## Security model: what is not in this repo

- **No secrets.** Tokens, keys, `~/.env`, R2 credentials and the bundle passphrase live only on the machine and inside
  the encrypted bundle. [`.env.example`](.env.example) holds local-only Docker database defaults and commented placeholders.
- **No client data.** Client repos, gcloud accounts and project IDs, project shortcuts and exclude patterns live in an
  untracked overlay, `~/.config/dotfiles/private/`, which the code reads when present and skips when absent. It travels in
  the secrets bundle. Formats with placeholder values: [`private.example/`](private.example/).
- **No private notes.** `.notes/` (project memory) and `.claude/` are gitignored; `.notes` reaches backups through `bak`.
- Inside a VM the installer does not enable the push timers and `bak` sends no status report, so a test guest never writes
  to the real bucket; the A-to-Z verdict fails if the guest could push.

## Quick start

This is my machine's setup, so read the module list before running it. On a fresh Omarchy install, from the repo (no
secrets bundle needed; modules that need tokens or private repos report a failure and the run continues):

```sh
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
./install/main.sh --list          # show tier 1 / tier 2 modules, run nothing
FORCE=1 ./install/main.sh         # FORCE=1: non-interactive
./install/test.sh
```

The one-liner (`curl -fsSL https://boot.ittisafur.com | sh`) does the same plus the secrets restore, and only works with my
authenticator. Operator details, every module and every knob: [`install/README.md`](install/README.md).

## Packages

| Package | Stowed by | Contents |
|---------|-----------|----------|
| `bash` | `dotfiles` | `~/.config/bash`: rc (history, ble.sh, mise, `~/.env`), aliases, functions, tmux dev layouts, DB client defaults; `~/.blerc` |
| `bin` | `dotfiles` | `~/.local/bin`: `bak`, `secrets-export`/`-import`, `boot-*`, `hindsight-capture`, `sync-shutdown`, `token-*`, `wslp`, `vmclip`, `im-toggle` |
| `hyprland` | `dotfiles` | Hyprland Lua overrides (bindings, input, monitors, look), desktop entries and icons, MySQL client wrappers |
| `omarchy` | `dotfiles` | Omarchy bar config and status scripts (CPU, RAM, WARP, backup sync), menu extension, default agent |
| `lazyvim` | `dotfiles` | Neovim (LazyVim): LSP, DAP, formatting, Jupyter via molten, REST client |
| `mise` | `dotfiles` | tool versions: node, python, go, rust, java, pnpm, bun, uv, kubectl, terraform, wrangler, and more |
| `tmux`, `mpv` | `dotfiles` | `tmux.conf` (nested-session prefixes for Omarchy and WSL); `mpv.conf` |
| `gcp-scripts` | `dotfiles` | `gcloud-use.sh`: switch gcloud configurations from a table |
| `git-hooks` | `dotfiles` | global hooks: git-lfs pass-through, `commit-msg` strips Cursor attribution trailers |
| `git` | `git` | `dotfiles.gitconfig`, included from `~/.config/git/config` |
| `restic`, `systemd` | `backup` | `~/.config/backup` (exclude rules, downloads include list, `bak.env.example`); bak user services and timers |
| `voxtype` | `apps` | voxtype dictation service and config |
| `zsh`, `waybar` | not stowed | legacy shell config and the pre-Quickshell bar, kept for reference |

Not stow packages: [`install/`](install/) (installer, tests, VM rig, WSL helpers), [`devtools/`](devtools/) (Postgres and
MySQL compose files, `db-smoke.sh`), [`hermes/`](hermes/) (Hermes agent preferences), [`private.example/`](private.example/).

## License

[MIT](LICENSE)
