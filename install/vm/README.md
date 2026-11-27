# Installer test rig (`install/vm/`)

Runs `FORCE=1 sh install/main.sh` + `install/test.sh` against the **current working tree** (uncommitted changes
included) on a clean machine. Nothing here needs sudo, touches your real `~/.tokens`, `~/.env` or `~/.ssh`,
or talks to Cloudflare. Dummy tokens only.

| Tier | What | Needs | Speed | Covers |
|---|---|---|---|---|
| 1 | Arch **container** + shim `omarchy` CLI | docker | ~6 min (cached image) | stow/dirs/tokens/bash/dev tools logic, pacman packages, idempotency, failure handling |
| 2 | Arch **cloud image under host qemu+KVM**, real systemd, throw-away qcow2 overlay | `qemu-system-x86_64`, `/dev/kvm`, `xorriso`, ssh | boot to SSH ~75 s | everything Tier 1 does + systemd services, user units, real Docker daemon, group changes |
| 3 | **Real Omarchy ISO** golden VM in libvirt, snapshot `fresh` | sudo once (`setup-host.sh`), you click through the Omarchy installer once | revert ~seconds | the full desktop: Hyprland, AUR, webapps, bar, `omarchy` CLI |

## Tier 1: container

```sh
install/vm/run.sh [outdir]          # SKIP="apps bengali" install/vm/run.sh   to skip modules
```

Results in `outdir` (default `/tmp/dotfiles-vm-out`): `main.out`, `main.rc`, `test.out`, `test.rc`,
`omarchy-shim.log` (every `omarchy ...` call the installer made), `bootstrap-*.log`.
`shim/omarchy`: `pkg add` -> `pacman -S`; `pkg aur add` -> fails (no AUR); `webapp/refresh/restart/setup` -> no-op;
`install ... --check` -> exit 1; `omarchy-default-terminal` / `omarchy-state` -> logged no-ops.
Debug shell: `docker run --rm -it -v "$PWD:/src:ro" -v /tmp/o:/out dotfiles-vm-t1 shell`.

Never mount the host docker socket here: the Postgres/MySQL modules use container names `postgres18` / `mysql97`
(and `FORCE_DB_RESET` wipes volumes) and would act on your real databases.

## Tier 2: qemu + KVM (no libvirt, no sudo)

```sh
install/vm/test-run.sh [outdir]     # env: SKIP, VM_DIR (default ~/.cache/dotfiles-vm), VM_PORT=2222, VM_MEM, VM_CPUS, KEEP=1
```

First run downloads the Arch cloud image (~0.5 GB) into `VM_DIR/base.qcow2`; it is never written to. Every run
creates `run.qcow2` as a backing-file overlay, so each run starts from a clean state. cloud-init (NoCloud seed ISO
built with xorriso) creates user `tester` with passwordless sudo and your throw-away key, installs the shim
`omarchy`, then `test-run.sh` copies the tree over ssh, runs the installer + tests and pulls the logs back.
Exit code 0 only if both `main.sh` and `test.sh` succeed. `KEEP=1` leaves the VM running; ssh with
`ssh -i $VM_DIR/id_ed25519 -p 2222 tester@127.0.0.1`.

## Tier 3: real Omarchy (needs sudo once)

```sh
install/vm/setup-host.sh            # wrapper over install/94-virt.sh (packages, libvirtd.socket, groups, default net, nocow)
# log out/in once so the libvirt group applies
install/vm/create-golden.sh         # virt-install Spice + vdagent/qemu-ga channels (VM_CPUS=10 VM_RAM_MB=12288 by default); click through Omarchy once in virt-manager (~10 min)
#   inside the VM: sudo systemctl enable --now sshd qemu-guest-agent spice-vdagentd
#                  sudo pacman -S --needed spice-vdagent qemu-guest-agent ; add your pubkey to ~/.ssh/authorized_keys
#   Clipboard is bidirectional only via virt-manager's Spice console (not VNC). Host `ssh tester@…` also shares the host clipboard.
#   (pubkeys are public: type/paste them in the guest or `ssh-copy-id`; they never go through R2 or the secrets bundle.
#    The guest login password lives only in ~/.tokens/.vm_golden_password (owner-only); the VM never changes it.)
# Snapshots: the firmware blocks INTERNAL live (memory) snapshots, so the golden VM has two (`virsh snapshot-list omarchy-golden --tree`):
#   `fresh`        OFFLINE (state shutoff, internal disk snapshot): reverts to a powered-off VM, `--running` boots it
#   `fresh-spice`  child of `fresh`, EXTERNAL memory+disk snapshot of the running desktop with the Spice/qemu-ga channels up
#                  (reverts straight into the logged-in session; this is the test-a2z.sh default)
#   re-create:  VM off -> `snapshot-create-as omarchy-golden fresh`;  VM on -> `snapshot-create-as omarchy-golden fresh-spice --diskspec vda,snapshot=external --memspec snapshot=external`
#   (never `--live` for an internal snapshot: it is refused)

GOLDEN=omarchy-golden VM_USER=tester install/vm/test-golden.sh              # revert -> ssh -> main.sh + test.sh
# After a one-liner with BACKUP_ADOPT (browsers/tabs/keyring), on the guest:
sh install/vm/check-browser-restore.sh /tmp/browser-restore-out   # RESULT=pass|fail; keyring password caveat is WARN-only
# Full migration cert (OTP one-liner + remote check):
/home/undefined/dotfiles/install/vm/launch-golden-migration-test.sh
#   reverts `fresh`, prints credential paths, opens virt-manager console + web login
install/vm/run-golden-migration-e2e.sh /tmp/golden-migration-e2e
#   after the one-liner it also reads the guest's installer log and writes <outdir>/tier1.seconds (target TIER1_MAX_SECONDS=600) plus the 5 slowest modules.
#   RESULT=pass needs all of: check-browser-restore, guest tier2.status state=done with an empty failed= list, clone-parity.sh.
#   All Tier 3 scripts take SNAPSHOT=<name> (default `fresh`), e.g. SNAPSHOT=fresh-spice for the Spice/clipboard snapshot.
#   then ONELINER_DONE=1 NO_REVERT=1 … after you finish the one-liner inside the guest
```

### A to Z, unattended: `test-a2z.sh`

```sh
install/vm/test-a2z.sh [outdir]         # default /tmp/a2z-out; A2Z_DRY_RUN=1 prints the plan and touches nothing
```

Reverts `SNAPSHOT` (default `fresh-spice`) `--running`, sets the guest clock/timezone, copies **only** the bearer
`~/.tokens/.boot` into the guest (mode 600 over ssh stdin), then runs the real `curl -fsSL https://boot.levantarlabs.com | sh`
through `ssh -tt` driven by `pty-feed.py`: it types the bundle passphrase at the age prompt (and the guest sudo password if
sudo ever asks; the guest has NOPASSWD, so normally never) and aborts if an authenticator-code prompt shows up (the bearer
replaces it). It then polls `guest-status.sh` until `tier2.status` is `done|failed` and no `bak adopt-*.status` is
`starting|running` (a status whose status+log files are quiet for 30 min, or whose pid is dead, counts as *stuck*, not as pending
forever), runs `TEST_TIER=all install/test.sh` on the guest and `clone-parity.sh`, and writes
`outdir/{tier1.seconds, main.rc-equivalent, test.out, test.rc, parity.txt, tier2.status, adopt.status, oneliner.log, summary.txt}`.
The last line is `PASS` only if tier 1 <= `TIER1_MAX_SECONDS` (600), tier 2 is `done` with an empty `failed=` list (by-design modules go in
`A2Z_ALLOW_FAILED="mod ..."`, default none), no adopt is failed or stuck, `test.sh` rc is 0, parity rc is 0 and the
guest cannot push (rule in `a2z-verdict.sh`) (no `bak-push.timer`/`bak-shutdown-push.service` enabled). The bearer (and any passphrase file) is always deleted from
the guest on exit. Knobs: `A2Z_TIMEOUT` (5400 s), `A2Z_POLL`, `A2Z_SHUTDOWN=1` (`virsh shutdown` at the end; never destroy),
`A2Z_USE_PASSPHRASE_FILE=1` (instead of relying on the pty: copy the passphrase to a 0600 file in the guest and set
`BOOT_PASSPHRASE_FILE` for the one-liner; shredded afterwards; the pty answer stays as a fallback for an installer without it),
`PARITY_SKIP`, `NO_REVERT=1`.

**Passphrase convention.** The secrets-bundle passphrase lives in `~/.tokens/.vm` on the host (the sudo/login password of the guest
in `~/.tokens/.vm_golden_password`). Scripts read those files; they are never echoed, never in argv or the environment, and
`pty-feed.py` replaces every occurrence with `***` in what it prints and logs (including a tty echo or a value split across reads).
`~/.tokens/.boot` (the bearer) is the only token copied into the guest before the restore; the VM must never use the Omarchy
shutdown menu (it runs `bak push` with the restored real R2 keys): stop it with `virsh shutdown`.

### Clone parity: `clone-parity.sh`

```sh
install/vm/clone-parity.sh [outdir]     # host vs guest; PARITY_GUEST=user@ip or the golden VM via virsh
install/vm/clone-parity.sh --manifest   # one machine's manifest (what runs on both sides; ssh feeds it via `sh -s`)
install/vm/clone-parity.sh --compare HOST.mf GUEST.mf [outdir]
```

Builds the same manifest on both machines (names, counts and sizes only; paths relative to each `$HOME`, remote URLs stripped of
credentials, no file contents or DB rows) and diffs it into a PASS/FAIL/WARN table with one reason per difference
(`outdir/parity.txt` has everything; the screen caps each section at `PARITY_MAX_LINES`=25). Exit 1 on any FAIL.
Sections: **a** git repos under `~/Works ~/Projects` (remote, branch, `.git`, dirty and unpushed counts; WARN when no remote),
**b** file path+size under `~/Works ~/Projects ~/Documents` minus the `restic/.config/backup/excludes.txt` patterns and `.git`,
**c** `.env*` names, `~/.tokens`, `~/.ssh`, `~/.cloudflared` names, **d** stow links into `~/dotfiles`, **e** `mise ls --current`,
**f** enabled user units, **g** `pacman -Qqe`, **h** postgres18/mysql97 database names and table counts (`docker exec`, root password
stays inside the container). Skip sections with `PARITY_SKIP="a b"`; a missing tool is a WARN, not a crash.
By-design differences (hardware/ucode/vulkan, steam, the VM rig's sshd/qemu-guest-agent/spice-vdagent, the push timers a VM must not
have, host-only passphrase files) are listed in `parity-allow.txt` (`<section> <glob>  # reason`) and print as ALLOW.

`wait-golden-install-and-cert.sh` no longer waits on `bak status` (a VM has no local snapshots and never pushes, so it never exits 0);
it waits on `guest-status.sh` (tier 2 final + adopts not pending, stuck ones reported) and then runs the e2e cert.

`create-golden.sh` / `setup-host.sh` default to `$HOME/Downloads/omarchy.iso`. The verified ISO (`omarchy-4.5.0-x86.iso`, GPG-checked against `omarchy-keyring`) lives only in the libvirt pool `default`; to re-create the VM use `OMARCHY_ISO=/var/lib/libvirt/images/omarchy-4.5.0-x86.iso` or download a fresh one and verify it with the `.sig`.

## Findings (2026-11-16)

- Omarchy's package repo (`https://pkgs.omarchy.org/stable/$arch`) is reachable and holds the real CLI, but the CLI
  ships inside the `omarchy` package (`/usr/share/omarchy/bin`), which depends on hyprland, sddm, limine hooks and snapper.
  Adding it to the cloud image would need `omarchy-keyring` trusted plus `pacman -S --nodeps`; not attempted. Even then
  `webapp`/`refresh`/`restart` need a Hyprland session, so the shim stays for Tiers 1-2 and Tier 3 covers the real CLI.
- Expected failures in Tiers 1-2 (not installer bugs): `hypr` (no `hyprland.lua`), `hermes`/`1password`/`op` (Omarchy-repo
  packages), AUR apps (`upwork`, `toptracker`, `electron36-bin`, OpenBangla), Trello/Slack/Postman webapps, default terminal,
  and `repos` (private clones with a dummy token). Tier 1 additionally has no Docker daemon or systemd.
- Bugs this rig found: `91-mysql.sh` skipped installing the MySQL client because the stowed `~/.local/bin/mysql` wrapper
  satisfied `command -v mysql` (fixed); the retired claude-mem installer module needed `unzip` for bun (fixed, module since
  removed); `main.sh` exit-code capture broke under `set -e` when any module failed (fixed, see below).
- `main.sh` fix (applied, `install/main.sh:57`): the wrapper line is
  `{ BOOTSTRAP_LOGGING=1 BOOTSTRAP_LOG="$BOOTSTRAP_LOG" sh "$0" "$@" && echo 0 >"$_rcf" || echo $? >"$_rcf"; } 2>&1 | tee "$BOOTSTRAP_LOG"`.

## Disk space (`guest-disk.sh`)

A revert to a snapshot recreates the disk layer at the size it had when the snapshot was taken (60 GB), and Omarchy's own
**Update needs at least 10 GB free** while the installer, the apps and the AUR builds need far more. So every script that reverts
the VM (`test-golden.sh`, `launch-golden-migration-test.sh`, `run-golden-migration-e2e.sh`, `test-a2z.sh`) runs
`install/vm/guest-disk.sh user@ip` right after the clock/timezone step: it grows the virtual disk to `VM_DISK_GB` (default 100,
sparse: the host only spends what the guest uses), extends the root partition and the filesystem inside the guest, and fails
when less than `VM_MIN_FREE_GB` (default 20) is free. `test-a2z.sh` treats that as fatal and refuses to install; the others warn.
`create-golden.sh` also creates new VMs with `VM_DISK_GB` (default 100). Growing only: nothing is shrunk or rewritten.
