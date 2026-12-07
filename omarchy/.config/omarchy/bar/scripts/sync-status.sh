#!/bin/sh
# Omarchy bar: bak sync status (local snapshots + push to R2). Reads state files only: no restic, no network.
# Icon/class: syncing (a bak job is really running), failed (a last run rc != 0), stale (push or a set overdue), ok.
# A set with no snapshot is "first backup pending" (class stays ok) until SYNC_STATUS_FIRST_GRACE_HOURS (default 36)
# after the local repo config mtime (else the bak state dir mtime); after that it is overdue like today.
# Inside a VM (systemd-detect-virt --quiet, or SYNC_STATUS_ASSUME_VM=1/0), a missing/old push is not stale.
# The tooltip renders in the bar's monospace font (plain text), so columns are padded to line up.
exec python3 -I - <<'PY'
import json, os, subprocess, time

S = os.environ.get("BAK_STATE_DIR", os.path.expanduser("~/.local/state/bak"))
LOCAL_REPO = os.environ.get("BAK_LOCAL_REPO", os.path.join(S, "local"))
now = int(time.time())
# set -> overdue after (seconds)
SETS = [("learnings", 3 * 3600), ("tabs", 3 * 3600), ("history", 36 * 3600),
        ("browsers", 14 * 86400), ("works", 48 * 3600), ("media", 48 * 3600)]


def rd(name):
    try:
        with open(os.path.join(S, name)) as f:
            return f.read().strip()
    except OSError:
        return ""


def num(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return None


def ago(ts):
    if ts is None:
        return "never"
    s = max(0, now - ts)
    if s >= 172800: return f"{s // 86400}d"
    if s >= 7200: return f"{s // 3600}h"
    if s >= 60: return f"{s // 60}m"
    return f"{s}s"


def size(b):  # decimal units, like the Cloudflare dashboard
    if b is None: return "–"
    for unit, d in (("GB", 1e9), ("MB", 1e6), ("kB", 1e3)):
        if b >= d: return f"{b / d:.2f} {unit}" if unit == "GB" else f"{b / d:.0f} {unit}"
    return f"{b} B"


def first_grace_hours():
    try:
        return max(0, float(os.environ.get("SYNC_STATUS_FIRST_GRACE_HOURS", "36")))
    except ValueError:
        return 36.0


def repo_birth_ts():
    # Prefer the restic repo config mtime; fall back to the bak state dir.
    for path in (os.path.join(LOCAL_REPO, "config"), S):
        try:
            return int(os.stat(path).st_mtime)
        except OSError:
            continue
    return None


def within_first_grace():
    birth = repo_birth_ts()
    if birth is None:
        return False
    return (now - birth) < first_grace_hours() * 3600


def in_vm():
    # Override for tests; otherwise systemd-detect-virt --quiet (0 = virtualized).
    v = os.environ.get("SYNC_STATUS_ASSUME_VM")
    if v == "1":
        return True
    if v == "0":
        return False
    try:
        return subprocess.run(["systemd-detect-virt", "--quiet"],
                             capture_output=True, timeout=3).returncode == 0
    except Exception:
        return False


def running_jobs():
    # Only jobs doing work now. bak-shutdown-push is RemainAfterExit (active until logout): never "running".
    try:
        out = subprocess.run(["systemctl", "--user", "list-units", "--no-legend", "--plain", "bak-*.service"],
                             capture_output=True, text=True, timeout=3).stdout
    except Exception:
        return []
    jobs = []
    for line in out.splitlines():
        f = line.split()
        if len(f) >= 4 and f[3] in ("running", "start", "start-pre", "start-post") and "shutdown-push" not in f[0]:
            name = f[0].removesuffix(".service").removeprefix("bak-")
            # bak-sync-now-<epoch> is the click wrapper, not a backup job: show it once, as "sync now".
            if name.startswith("sync-now-"):
                name = "sync now"
            if name not in jobs:
                jobs.append(name)
    return jobs


try:
    tag_sizes = json.loads(rd("tag-sizes.json") or "{}")
except ValueError:
    tag_sizes = {}

failed = stale = False
grace = within_first_grace()
vm = in_vm()
rows = []
for tag, lim in SETS:
    ts, rc = num(rd(f"last-{tag}.ts")), rd(f"last-{tag}.rc")
    if rc and rc != "0":
        mark, note, failed = "✗", f"failed (rc {rc})", True
    elif ts is None:
        if grace:
            mark, note = "·", "first backup pending"
        else:
            mark, note, stale = "!", "overdue", True
    elif now - ts > lim:
        mark, note, stale = "!", "overdue", True
    else:
        mark, note = "✓", ""
    sb = (tag_sizes.get(tag) or {}).get("sizeBytes")
    rows.append(f" {mark} {tag:<10}{ago(ts):>4} ago {size(sb):>9}  {note}".rstrip())

lp = num(rd("last-push.ts"))
push_age_stale = lp is None or now - lp > 7200
if vm:
    # Missing or old push never raises stale inside a VM (push is intentionally disabled).
    pass
elif push_age_stale:
    stale = True

jobs = running_jobs()
if jobs:
    cls, icon, head = "syncing", "󰓦", "syncing: " + ", ".join(jobs)
elif failed:
    cls, icon, head = "failed", "󰀦", "a backup failed"
elif stale:
    cls, icon, head = "stale", "󰓧", "something is overdue"
else:
    cls, icon, head = "ok", "󰓦", "all synced"

W = 42
rule = " " + "─" * (W - 1)
room = W - 10  # " bak sync" + one space
if len(head) > room:
    head = head[: room - 1] + "…"
lines = [f" bak sync {head:>{room}}", rule, f"   {'set':<10}{'last run':>8}{'size':>10}"] + rows + [rule]

# R2: <state>/remote-size "ts bytes objects list|restic"; <state>/cf-size "sample_epoch bytes objects fetched"
r = rd("remote-size").split()
rt, rb = (num(r[0]), num(r[1])) if len(r) >= 2 else (None, None)
budget = num(os.environ.get("BAK_REMOTE_BUDGET")) or 6442450944
if rb is not None:
    pct = min(100, round(rb * 100 / budget))
    bar = "█" * (pct // 10) + "░" * (10 - pct // 10)
    live = "live" if len(r) >= 4 and r[3] == "list" else "est."
    lines.append(f" R2 {size(rb):>11} {live}   {bar} {pct:>3}%")
    if vm:
        lines.append(f"    budget {size(budget)} · push: disabled in VMs · measured {ago(rt)}")
    else:
        lines.append(f"    budget {size(budget)} · pushed {ago(lp)} · measured {ago(rt)}")
    c = rd("cf-size").split()
    ct, cb = (num(c[0]), num(c[1])) if len(c) >= 2 else (None, None)
    if cb is not None and abs(cb - rb) > max(0.05 * rb, 50e6):
        lines.append(f"    CF dashboard {size(cb)}, sampled {time.strftime('%H:%M', time.localtime(ct))}"
                     + (" (stale)" if ct and rt and ct < rt else ""))
elif vm:
    lines.append(" R2  push: disabled in VMs")
else:
    lines.append(f" R2  pushed {ago(lp)} ago (size not measured yet)")
lines += [rule, f" {'click: sync now':<20}{'right-click: details':>{W - 21}}"]

# The tooltip centres each line, so pad every line to the same width: otherwise a longer row
# (e.g. one with "failed (rc 1)") is shifted left of the others.
width = max(len(l) for l in lines)
lines = [l.ljust(width) for l in lines]
print(json.dumps({"text": icon, "tooltip": "\n".join(lines), "class": cls}, ensure_ascii=False))
PY
