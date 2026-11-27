#!/usr/bin/env python3
"""Run a command on a pseudo-terminal and answer its secret prompts from files, unattended.

  python3 -I pty-feed.py [--log FILE] [--timeout SECS] [--max-tries N]
                         [--answer REGEX FILE]... [--abort-on REGEX]... -- command [args...]

The command gets a controlling pty (so `ssh -tt`, sudo and age, which read /dev/tty, work). Its output goes to our
stdout. Whenever the recent output matches an --answer REGEX (case-insensitive), the first line of FILE is typed
into the pty. The files are read here, in this process only: a secret is never in argv, in the environment, or
in the output: every occurrence is replaced by *** in what we print and what --log records, including the echo
a tty can add and a secret split across two reads.

Each prompt is answered at most --max-tries times (default 3), so a wrong passphrase ends in the command's own
failure instead of a loop. --abort-on kills the command when a pattern appears (e.g. an unexpected OTP prompt).
Exit status: the command's, 124 on --timeout, 125 on --abort-on.
"""
import argparse
import errno
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time


def read_secret(path):
    with open(path, "rb") as fh:
        data = fh.read()
    line = data.split(b"\n", 1)[0].rstrip(b"\r")
    if not line:
        raise SystemExit("pty-feed: secret file %s is empty" % path)
    return line


class Scrubber:
    """Replace secrets in a byte stream; hold back only a tail that could still become a secret."""

    def __init__(self, secrets):
        self.secrets = sorted(set(secrets), key=len, reverse=True)
        self.pending = b""

    def feed(self, chunk, final=False):
        data = self.pending + chunk
        for s in self.secrets:
            data = data.replace(s, b"***")
        hold = 0
        if not final:
            for s in self.secrets:
                for k in range(min(len(s) - 1, len(data)), 0, -1):
                    if data.endswith(s[:k]):
                        hold = max(hold, k)
                        break
        self.pending = data[len(data) - hold:] if hold else b""
        return data[: len(data) - hold] if hold else data


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--log")
    ap.add_argument("--timeout", type=float, default=0)
    ap.add_argument("--max-tries", type=int, default=3)
    ap.add_argument("--answer", nargs=2, action="append", default=[], metavar=("REGEX", "FILE"))
    ap.add_argument("--abort-on", action="append", default=[], metavar="REGEX")
    ap.add_argument("cmd", nargs=argparse.REMAINDER)
    a = ap.parse_args()
    cmd = a.cmd[1:] if a.cmd[:1] == ["--"] else a.cmd
    if not cmd:
        ap.error("no command")

    rules = []  # [compiled regex, secret bytes, tries]
    secrets = []
    for rx, path in a.answer:
        sec = read_secret(path)
        secrets.append(sec)
        rules.append([re.compile(rx.encode(), re.I), sec, 0])
    aborts = [re.compile(r.encode(), re.I) for r in a.abort_on]
    scrub = Scrubber(secrets)
    log = open(a.log, "ab", buffering=0) if a.log else None
    if log:
        os.fchmod(log.fileno(), 0o600)

    pid, fd = pty.fork()
    if pid == 0:
        try:
            os.execvp(cmd[0], cmd)
        except OSError as e:
            sys.stderr.write("pty-feed: cannot run %s: %s\n" % (cmd[0], e))
            os._exit(127)
    # wide pty: a prompt that wraps in 80 columns can split the text a pattern waits for
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 250, 0, 0))

    def emit(data):
        if data:
            os.write(1, data)
            if log:
                log.write(data)

    def stop(sig=signal.SIGTERM):
        try:
            os.kill(pid, sig)
        except OSError:
            pass

    signal.signal(signal.SIGTERM, lambda *_: (stop(), sys.exit(143)))
    signal.signal(signal.SIGINT, lambda *_: (stop(), sys.exit(130)))
    t0 = time.time()
    recent = b""
    rc_override = None
    while True:
        wait = 0.3
        if a.timeout:
            left = a.timeout - (time.time() - t0)
            if left <= 0:
                stop()
                rc_override = 124
                break
            wait = min(wait, left)
        r, _, _ = select.select([fd], [], [], wait)
        if not r:
            emit(scrub.feed(b""))  # idle: show what we held back if it can no longer be a secret
            continue
        try:
            chunk = os.read(fd, 65536)
        except OSError as e:
            if e.errno == errno.EIO:
                break
            raise
        if not chunk:
            break
        emit(scrub.feed(chunk))
        recent = (recent + chunk)[-4096:]
        if any(rx.search(recent) for rx in aborts):
            emit(b"\r\npty-feed: abort pattern seen; stopping the command\r\n")
            stop()
            rc_override = 125
            break
        for rule in rules:
            if rule[0].search(recent):
                recent = b""
                if rule[2] >= a.max_tries:
                    emit(b"\r\npty-feed: prompt came back after %d answers; not answering again\r\n" % rule[2])
                    break
                rule[2] += 1
                time.sleep(0.3)  # let the program switch the tty to no-echo first
                os.write(fd, rule[1] + b"\n")
                break
    emit(scrub.feed(b"", final=True))
    status = 0
    try:
        if rc_override is not None:  # we stopped it: TERM was sent, KILL if it ignores that
            for _ in range(30):
                done, status = os.waitpid(pid, os.WNOHANG)
                if done:
                    break
                time.sleep(0.1)
            else:
                stop(signal.SIGKILL)
                _, status = os.waitpid(pid, 0)
        else:
            _, status = os.waitpid(pid, 0)
    except OSError:
        pass
    if rc_override is not None:
        return rc_override
    if os.WIFEXITED(status):
        return os.WEXITSTATUS(status)
    return 128 + os.WTERMSIG(status) if os.WIFSIGNALED(status) else 1


if __name__ == "__main__":
    sys.exit(main())
