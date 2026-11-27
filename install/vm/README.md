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
virsh -c qemu:///system snapshot-create-as omarchy-golden fresh --live      # snapshot while RUNNING (no LUKS prompt on revert)

GOLDEN=omarchy-golden VM_USER=tester install/vm/test-golden.sh              # revert -> ssh -> main.sh + test.sh
# After a one-liner with BACKUP_ADOPT (browsers/tabs/keyring), on the guest:
sh install/vm/check-browser-restore.sh /tmp/browser-restore-out   # RESULT=pass|fail; keyring password caveat is WARN-only
# Full migration cert (OTP one-liner + remote check):
/home/undefined/dotfiles/install/vm/launch-golden-migration-test.sh
#   reverts `fresh`, prints credential paths, opens virt-manager console + web login
install/vm/run-golden-migration-e2e.sh /tmp/golden-migration-e2e
#   after the one-liner it also reads the guest's installer log and writes <outdir>/tier1.seconds (target TIER1_MAX_SECONDS=600) plus the 5 slowest modules.
#   All Tier 3 scripts take SNAPSHOT=<name> (default `fresh`), e.g. SNAPSHOT=fresh-spice for the Spice/clipboard snapshot.
#   then ONELINER_DONE=1 NO_REVERT=1 … after you finish the one-liner inside the guest
```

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
  satisfied `command -v mysql` (fixed); `85-claude-mem.sh` needed `unzip` for bun (fixed); `main.sh` exit-code capture
  breaks under `set -e` when any module fails (reported, see below).
- `main.sh` fix (not applied here): replace the wrapper line with
  `{ BOOTSTRAP_LOGGING=1 BOOTSTRAP_LOG="$BOOTSTRAP_LOG" sh "$0" "$@" && echo 0 >"$_rcf" || echo $? >"$_rcf"; } 2>&1 | tee "$BOOTSTRAP_LOG"`.