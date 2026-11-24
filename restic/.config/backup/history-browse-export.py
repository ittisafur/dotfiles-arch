#!/usr/bin/env python3
"""Build BrowseHistoryDoc JSON from a bak history-stage directory (read-only sqlite)."""
from __future__ import annotations

import json
import os
import sqlite3
import sys
from pathlib import Path

MAX_VISITS = 5000
MAX_BOOKMARKS = 2000


def chromium_visits(db: Path, browser: str, profile: str) -> list[dict]:
    out: list[dict] = []
    if not db.is_file():
        return out
    try:
        con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    except sqlite3.Error:
        return out
    try:
        cur = con.execute(
            """
            SELECT u.url, u.title, v.visit_time, v.from_visit
            FROM visits v
            JOIN urls u ON u.id = v.url
            ORDER BY v.visit_time DESC
            LIMIT ?
            """,
            (MAX_VISITS,),
        )
        for url, title, visit_time, from_visit in cur:
            # Chrome visit_time: microseconds since 1601-01-01
            ts = None
            if visit_time:
                ts = int((visit_time / 1_000_000) - 11_644_473_600)
            out.append(
                {
                    "browser": browser,
                    "profile": profile,
                    "url": url or "",
                    "title": (title or "")[:500],
                    "visitedTs": ts,
                    "typed": from_visit == 0,
                }
            )
    except sqlite3.Error:
        pass
    finally:
        con.close()
    return out


def chromium_bookmarks(db: Path, browser: str, profile: str) -> list[dict]:
    out: list[dict] = []
    for name in ("Bookmarks", "AccountBookmarks"):
        b = db.parent / name if db.name == "History" else db
        if not b.is_file():
            continue
        try:
            con = sqlite3.connect(f"file:{b}?mode=ro", uri=True)
        except sqlite3.Error:
            continue
        try:
            roots = con.execute("SELECT title, url, type FROM bookmarks WHERE url IS NOT NULL AND url != '' LIMIT ?", (MAX_BOOKMARKS,)).fetchall()
            for title, url, typ in roots:
                out.append(
                    {
                        "browser": browser,
                        "profile": profile,
                        "title": (title or "")[:500],
                        "url": url or "",
                        "folder": typ != 1,
                    }
                )
        except sqlite3.Error:
            pass
        finally:
            con.close()
    return out


def firefox_visits(db: Path, profile: str) -> list[dict]:
    out: list[dict] = []
    if not db.is_file():
        return out
    try:
        con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    except sqlite3.Error:
        return out
    try:
        cur = con.execute(
            """
            SELECT p.url, p.title, h.visit_date
            FROM moz_historyvisits h
            JOIN moz_places p ON p.id = h.place_id
            ORDER BY h.visit_date DESC
            LIMIT ?
            """,
            (MAX_VISITS,),
        )
        for url, title, visit_date in cur:
            ts = int(visit_date / 1_000_000) if visit_date else None
            out.append(
                {
                    "browser": "firefox",
                    "profile": profile,
                    "url": url or "",
                    "title": (title or "")[:500],
                    "visitedTs": ts,
                    "typed": False,
                }
            )
    except sqlite3.Error:
        pass
    finally:
        con.close()
    return out


BROWSER_DIRS = {
    "google-chrome": "chrome",
    "chromium": "chromium",
    "BraveSoftware": "brave",
    "BraveSoftware/Brave-Browser": "brave",
    "vivaldi": "vivaldi",
    "microsoft-edge": "edge",
}


def _chromium_meta(rel: Path) -> tuple[str, str]:
    parts = rel.parts
    browser, profile = "chromium", "Default"
    for i, p in enumerate(parts):
        if p in BROWSER_DIRS:
            browser = BROWSER_DIRS[p]
            if p == "BraveSoftware" and i + 1 < len(parts) and parts[i + 1] == "Brave-Browser":
                profile = parts[i + 2] if i + 2 < len(parts) else "Default"
            else:
                profile = parts[i + 1] if i + 1 < len(parts) else "Default"
            break
        if p == "mozilla" or p == "firefox":
            return "firefox", parts[-1] if parts else "default"
    return browser, profile


def walk_stage(stage: Path) -> tuple[list[dict], list[dict]]:
    visits: list[dict] = []
    bookmarks: list[dict] = []
    conf = stage
    if not conf.is_dir():
        return visits, bookmarks
    for root, _dirs, files in os.walk(conf):
        rp = Path(root)
        rel = rp.relative_to(conf)
        if "History" in files:
            browser, profile = _chromium_meta(rel)
            hist = rp / "History"
            visits.extend(chromium_visits(hist, browser, profile))
            bookmarks.extend(chromium_bookmarks(hist, browser, profile))
        if "places.sqlite" in files:
            _b, profile = _chromium_meta(rel)
            visits.extend(firefox_visits(rp / "places.sqlite", profile))
    return visits, bookmarks


def main() -> int:
    if len(sys.argv) < 4:
        print("usage: history-browse-export.py <stage-dir> <host> <captured-ts>", file=sys.stderr)
        return 2
    stage = Path(sys.argv[1])
    host = sys.argv[2]
    captured = int(sys.argv[3])
    visits, bookmarks = walk_stage(stage)
    doc = {
        "version": 1,
        "host": host,
        "capturedTs": captured,
        "visits": visits[:MAX_VISITS],
        "bookmarks": bookmarks[:MAX_BOOKMARKS],
    }
    json.dump(doc, sys.stdout, ensure_ascii=False, separators=(",", ":"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())