#!/usr/bin/env python3
# Omarchy bar: bak sync status (local snapshots + push to R2). Reads state files only: no restic, no network.
# Icon/class: syncing (a bak job is really running), failed (a last run rc != 0), stale (push or a set overdue), ok.
# The tooltip renders in the bar's monospace font (plain text), so columns are padded to line up.
import json, os, subprocess, time

S = os.environ.get("BAK_STATE_DIR", os.path.expanduser("~/.local/state/bak"))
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
            jobs.append(f[0].removesuffix(".service").removeprefix("bak-"))
    return jobs


try:
    tag_sizes = json.loads(rd("tag-sizes.json") or "{}")
except ValueError:
    tag_sizes = {}

failed = stale = False
rows = []
for tag, lim in SETS:
    ts, rc = num(rd(f"last-{tag}.ts")), rd(f"last-{tag}.rc")
    if rc and rc != "0":
        mark, note, failed = "✗", f"failed (rc {rc})", True
    elif ts is None:
        mark, note = "·", "no snapshot yet"
    elif now - ts > lim:
        mark, note, stale = "!", "overdue", True
    else:
        mark, note = "✓", ""
    sb = (tag_sizes.get(tag) or {}).get("sizeBytes")
    rows.append(f" {mark} {tag:<10}{ago(ts):>4} ago {size(sb):>9}  {note}".rstrip())

lp = num(rd("last-push.ts"))
if lp is None or now - lp > 7200:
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
lines = [f" bak sync{head:>{W - 9}}", rule, f"   {'set':<10}{'last run':>8}{'size':>10}"] + rows + [rule]

# R2: <state>/remote-size "ts bytes objects list|restic"; <state>/cf-size "sample_epoch bytes objects fetched"
r = rd("remote-size").split()
rt, rb = (num(r[0]), num(r[1])) if len(r) >= 2 else (None, None)
budget = num(os.environ.get("BAK_REMOTE_BUDGET")) or 6442450944
if rb is not None:
    pct = min(100, round(rb * 100 / budget))
    bar = "█" * (pct // 10) + "░" * (10 - pct // 10)
    live = "live" if len(r) >= 4 and r[3] == "list" else "est."
    lines.append(f" R2 {size(rb):>11} {live}   {bar} {pct:>3}%")
    lines.append(f"    budget {size(budget)} · pushed {ago(lp)} · measured {ago(rt)}")
    c = rd("cf-size").split()
    ct, cb = (num(c[0]), num(c[1])) if len(c) >= 2 else (None, None)
    if cb is not None and abs(cb - rb) > max(0.05 * rb, 50e6):
        lines.append(f"    CF dashboard {size(cb)}, sampled {time.strftime('%H:%M', time.localtime(ct))}"
                     + (" (stale)" if ct and rt and ct < rt else ""))
else:
    lines.append(f" R2  pushed {ago(lp)} ago (size not measured yet)")
lines += [rule, f" {'click: sync now':<20}{'right-click: details':>{W - 21}}"]

print(json.dumps({"text": icon, "tooltip": "\n".join(lines), "class": cls}, ensure_ascii=False))
