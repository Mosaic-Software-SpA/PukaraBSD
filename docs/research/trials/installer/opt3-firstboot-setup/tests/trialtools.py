# Installer trials: helpers shared by the test drivers (T2, T3, T9).
#
# Uses the alpha's own guest code (scripts/alpha/guest.py, make-image.py) from
# the trial's worktree, with PUKARA_BUILD naming the trial's build directory
# (. build/trials/NAME/env.sh). Run every driver under vmslot.
#
# The prompt engine answers OpenBSD's installer (and a first-boot program)
# the way a person at the serial console would: it waits until the guest has
# printed nothing for a few seconds and the last line on the screen looks like
# a question, then answers it. Every answer is recorded: Enter, or what had to
# be typed and why.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
import time

import pexpect

BUILD = os.environ.get("PUKARA_BUILD")
if not BUILD or not os.path.isdir(BUILD):
    sys.exit("set PUKARA_BUILD (. build/trials/NAME/env.sh)")
SRC = os.path.join(os.path.dirname(BUILD), "src")
ALPHA = os.path.join(SRC, "scripts", "alpha")
sys.path.insert(0, ALPHA)
import guest  # noqa: E402

_spec = importlib.util.spec_from_file_location("make_image", os.path.join(ALPHA, "make-image.py"))
mi = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mi)

ESCAPE = re.compile(r"\x1b\[[0-9;?=]*[A-Za-z]")


def screen(text):
    """What a person would read: escapes out, carriage-return redraws kept as
    their last state."""
    return mi.screen_lines(text.encode() if isinstance(text, str) else text)


def stamp():
    return time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())


def write_private(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as handle:
        handle.write(text)


# ---- the target disk ----------------------------------------------------------

def disk_hash(path, scratch, force_share=False):
    """SHA-256 of the disk's guest-visible content: qemu-img converts the
    image to a sparse raw file, which is hashed and deleted."""
    raw = os.path.join(scratch, os.path.basename(path) + f".{os.getpid()}.raw")
    command = ["qemu-img", "convert"] + (["-U"] if force_share else []) + ["-O", "raw", path, raw]
    subprocess.run(command, check=True, capture_output=True)
    digest = hashlib.sha256()
    try:
        with open(raw, "rb") as handle:
            for block in iter(lambda: handle.read(1 << 24), b""):
                digest.update(block)
    finally:
        os.remove(raw)
    return digest.hexdigest()


def disk_map(path, force_share=False):
    """The extents of the image that hold data (qemu-img map), as text."""
    command = ["qemu-img", "map"] + (["-U"] if force_share else []) + ["--output=json", path]
    out = subprocess.run(command, check=True, capture_output=True, text=True).stdout
    extents = json.loads(out)
    data = [e for e in extents if e.get("data")]
    total = sum(e["length"] for e in data)
    lines = [f"{len(data)} extents with data, {total} bytes"]
    for e in data[:40]:
        lines.append(f"  offset {e['start']:>14}  length {e['length']:>12}")
    if len(data) > 40:
        lines.append(f"  ... {len(data) - 40} more")
    return "\n".join(lines), total


def read_sectors(path, first, count, scratch):
    """Bytes of sectors [first, first+count) of an image's guest view."""
    raw = os.path.join(scratch, f"sectors.{os.getpid()}.raw")
    subprocess.run(["qemu-img", "dd", "-f", "qcow2", "-O", "raw", f"if={path}", f"of={raw}",
                    "bs=512", f"skip={first}", f"count={count}"], check=True, capture_output=True)
    try:
        with open(raw, "rb") as handle:
            return handle.read()
    finally:
        os.remove(raw)


# ---- the console --------------------------------------------------------------

# Every question of the installer, of login and of the boot loader ends in
# one of these followed by one space; kernel lines end without the space.
PROMPT_END = re.compile(r"(\?|\]|:|\)|>) $")


class Console:
    """Reads a guest's console into a transcript and answers its questions.
    answers: list of (regex on the question line, policy) where policy is
      "enter"                       press Enter, always
      ("type", text, why)           type text at once
      ("retry", text, why)          press Enter first; if the same question
                                    comes back, type text
      ("secret", text, why)         like retry, but text is sent without
                                    logging (passwords)
      ("secret-now", text, why)     send text at once, without logging
      ("once", text, why)           type text the first time, Enter after
      ("seq", [text, ...], why)     the n-th time, the n-th text (Enter
                                    when the list is used up)
    A question that matches no entry gets Enter. A question that comes back
    three times after the same answer stops the run (stuck)."""

    def __init__(self, vm, answers, quiet=4.0, scrub=()):
        self.vm = vm
        self.answers = answers
        self.quiet = quiet
        self.scrub = [s for s in scrub if s]
        self.raw = ""
        self.events = []          # (time, question, what was sent, why)
        self.asked = {}           # question text -> times seen
        self.last_question = None
        self.repeat = 0

    def _read(self, timeout):
        """Read until the guest has been quiet for self.quiet seconds, or
        until timeout. Returns the new text."""
        got = ""
        deadline = time.time() + timeout
        last = time.time()
        while time.time() < deadline:
            try:
                data = self.vm.child.read_nonblocking(65536, timeout=1)
                text = data.decode("utf-8", "replace")
                got += text
                self.raw += text
                last = time.time()
            except pexpect.TIMEOUT:
                if got and time.time() - last >= self.quiet:
                    break
            except pexpect.EOF:
                raise guest.GuestEnded(f"{self.vm.name}: QEMU ended")
        return got

    def last_line(self):
        text = ESCAPE.sub("", self.raw)
        tail = text.replace("\r\n", "\n").split("\n")[-1]
        tail = tail.split("\r")[-1]
        return tail

    def send(self, text, secret=False):
        if secret:
            self.vm.send_secret(text + "\r")
        else:
            self.vm.sendline(text)

    def run_until(self, done, timeout, stop=None):
        """Answer questions until `done` (a regex) appears in the transcript
        after the start, or `stop` appears (returns "stop"), or QEMU ends
        (returns "ended"). Returns "done"."""
        start = len(self.raw)
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                self._read(min(60, max(1, deadline - time.time())))
            except guest.GuestEnded:
                return "ended"
            new = self.raw[start:]
            if done and re.search(done, new):
                return "done"
            if stop and re.search(stop, new):
                return "stop"
            line = self.last_line()
            if not line.strip() or not PROMPT_END.search(line):
                continue
            # Quiet, and the last line looks like a question: answer it.
            self.answer(line.strip())
        raise guest.GuestError(f"{self.vm.name}: no end after {timeout}s; last line {self.last_line()!r}")

    def answer(self, question):
        n = self.asked.get(question, 0) + 1
        self.asked[question] = n
        if question == self.last_question:
            self.repeat += 1
        else:
            self.repeat, self.last_question = 0, question
        policy = "enter"
        for pattern, value in self.answers:
            if re.search(pattern, question):
                policy = value
                break
        sent, why, secret = "", "", False
        if policy == "enter":
            sent = ""
        elif policy[0] == "type":
            sent, why = policy[1], policy[2]
        elif policy[0] in ("retry", "secret"):
            if n == 1:
                sent, why = "", "Enter first"
            else:
                sent, why, secret = policy[1], policy[2], policy[0] == "secret"
        elif policy[0] == "secret-now":
            sent, why, secret = policy[1], policy[2], True
        elif policy[0] == "once":
            sent, why = (policy[1], policy[2]) if n == 1 else ("", "")
        elif policy[0] == "seq":
            sent, why = (policy[1][n - 1], policy[2]) if n <= len(policy[1]) else ("", "")
        if self.repeat >= 3 and sent == "":
            raise guest.GuestError(f"{self.vm.name}: stuck at {question!r} after Enter three times")
        shown = "<secret>" if secret else (repr(sent) if sent else "Enter")
        self.events.append((time.strftime("%H:%M:%S"), question, shown, why))
        self.send(sent, secret=secret)

    def transcript(self):
        text = "\n".join(screen(self.raw))
        for secret in self.scrub:
            text = text.replace(secret, "<secret>")
        return text

    def answers_table(self):
        rows = ["| time | question (as shown) | answer | why |", "|---|---|---|---|"]
        for t, q, a, why in self.events:
            q = q.replace("|", "\\|")
            rows.append(f"| {t} | `{q}` | {a} | {why} |")
        return "\n".join(rows)
