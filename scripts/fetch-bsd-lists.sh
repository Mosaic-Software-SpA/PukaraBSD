#!/usr/bin/env bash
# SPDX-License-Identifier: ISC
#
# Copyright (c) 2026 Mosaic Software SpA
#
# Permission to use, copy, modify, and distribute this software for any
# purpose with or without fee is hereby granted, provided that the above
# copyright notice and this permission notice appear in all copies.
#
# THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
# WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
# MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
# ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
# WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
# ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
# OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
#
# fetch-bsd-lists.sh - politely mirror BSD mailing-list archives from Gmane (NNTP).
#
# Source: news.gmane.io, which carries full headers (Message-ID, References,
# Date). marc.info has no bulk export and strips headers; see
# docs/research/HANDOFF.md for the source survey.
#
# Speed and rate limiting:
#   * runs as fast as the server answers (--interval 0 by default), over exactly
#     one NNTP connection (never parallel);
#   * when the server refuses with a rate-limit reply (400/403/480/502) whose text
#     names a wait ("try again in 60 seconds", "wait 5 minutes", "retry after 30"),
#     it sleeps exactly that long (plus 1 s) and continues at full speed. NNTP has no
#     standard Retry-After field, so the wait can only come from the reply text.
#     When a reply names more than one duration, the longest is the wait;
#   * a stated wait of more than one day is never shortened: the run stops and
#     says when to run the same command again;
#   * a refusal without a stated wait, or a silent disconnect, falls back to
#     exponential backoff (15 s doubling, up to 15 min); aborts after
#     --max-failures consecutive unexplained failures;
#   * overview (OVER) is fetched first, so it requests only articles that exist;
#   * use --interval N to add a fixed pause between commands if you prefer;
#   * every progress line gives the articles still to fetch and an ETA. The
#     ETA is worked out again each time from the speed of the last ten
#     minutes, waits included, so it follows the server as the run goes on;
#   * fully resumable: cached articles are never requested again, so
#     re-running after Ctrl-C or a crash continues where it stopped. A run
#     ended by Ctrl-C exits with status 130, so nothing takes it for complete.
#
# What the server sends is not trusted. Its words reach the terminal, the log
# and the group list only with every non-printable character replaced by "?",
# so a reply cannot move the cursor, recolour or rewrite what is shown; that
# holds for errors as well, which end the run with one cleaned line and no
# traceback. Article bytes are stored exactly as received. A line of more
# than 1 MiB or a reply of more than 64 MiB is treated as a failure, so the
# server cannot fill memory. A group is stored only if its name is made of
# letters, digits, ".", "_", "+" and "-" and begins with a letter or digit;
# any other is skipped, so nothing is written outside its own directory.
#
# The default connection is plain text: anyone on the path can read it and
# change it. --tls checks the server's certificate and name.
#
# An archive belongs to one server: its name is kept in server.txt beside
# the log, and a run against another server with the same --out is refused,
# because article numbers differ from one server to another. An archive
# made before this file existed takes the server of the next run.
#
# What a run remembers. An article the server said it does not have is
# noted in missing.txt and not asked for again; an overview of a full block
# of a thousand numbers is kept and not asked for again. An overview that
# came back empty is never kept. --recheck asks again for both: use it when
# an earlier run may have been lied to, or the server has restored articles.
#
# Usage:
#   scripts/fetch-bsd-lists.sh --plan         # list matching groups, sizes, ETA; no downloads
#   scripts/fetch-bsd-lists.sh                # download everything matched (asks first)
#   scripts/fetch-bsd-lists.sh --only 'openbsd\.(tech|bugs)' --yes
#   scripts/fetch-bsd-lists.sh --help
#
# Requirements: bash, python3 >= 3.8 (standard library only), outbound TCP 119
# (or 563 with --tls). Output defaults to ./mail-archive in the repo root.
set -euo pipefail

if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is required" >&2; exit 1
fi
if ! python3 -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)'; then
  echo "error: python3 >= 3.8 is required" >&2; exit 1
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
payload="$(mktemp "${TMPDIR:-/tmp}/fetch-bsd-lists.XXXXXX")"
trap 'rm -f "$payload"' EXIT

cat >"$payload" <<'PY'
import argparse, collections, os, random, re, socket, ssl, sys, time

PATTERNS = [
    "gmane.os.openbsd.*",            # tech, bugs, misc, announce, source-changes, ports ...
    "gmane.os.netbsd.*",             # tech-kern, tech-security, netbsd-bugs, port-* ...
    "gmane.comp.security.openssh.*", # openssh-unix-dev, openssh-unix-announce
]
# Groups matching this are fetched first (most useful for the security research).
PRIORITY_RE = re.compile(r"(secur|announce|tech|bugs|kern|unix-dev)")
CHUNK = 1000
MAX_WAIT = 86400.0  # a server-stated wait longer than this stops the run
MAX_LINE = 1 << 20   # bytes in one line from the server
MAX_REPLY = 64 << 20  # bytes in one multi-line reply (an article, an overview)
GROUP_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]*\Z")  # names we store


def clean(text):
    """Text that is safe to show: every non-printable character becomes "?"."""
    return "".join(c if c.isprintable() else "?" for c in str(text))


def log(msg, fh=None):
    line = time.strftime("%Y-%m-%d %H:%M:%S ") + clean(msg)
    print(line, flush=True)
    if fh:
        fh.write(line + "\n"); fh.flush()


class Transient(Exception):
    """Network or server condition worth retrying; retry_after is a server-stated wait."""

    def __init__(self, msg, retry_after=None):
        super().__init__(msg)
        self.retry_after = retry_after


_UNITS = {"s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1,
          "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60,
          "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600}
_WAIT_UNIT_RE = re.compile(
    r"(\d+(?:\.\d+)?)\s*(seconds?|secs?|minutes?|mins?|hours?|hrs?|[smh])\b", re.I)
_WAIT_BARE_RE = re.compile(r"(?:retry|try again|wait|back off)\D{0,20}?(\d+(?:\.\d+)?)", re.I)


def parse_wait(text):
    """Seconds a server reply asks us to wait, or None if it states no wait."""
    # A reply may name more than one duration ("1 second per request; retry
    # after 60 seconds"). The longest is taken: waiting too long costs time,
    # coming back too early breaks the server's limit.
    waits = [float(n) * _UNITS[u.lower()] for n, u in _WAIT_UNIT_RE.findall(text)]
    waits += [float(n) for n in _WAIT_BARE_RE.findall(text)]  # no unit: seconds
    return max(waits) if waits else None


class Limiter:
    def __init__(self, interval):
        self.interval, self.last = interval, 0.0

    def wait(self):
        if self.interval <= 0:
            return
        gap = self.interval * random.uniform(1.0, 1.25)
        delay = self.last + gap - time.monotonic()
        if delay > 0:
            time.sleep(delay)
        self.last = time.monotonic()


class NNTP:
    def __init__(self, host, port, tls, timeout, limiter):
        self.host, self.port, self.tls, self.timeout = host, port, tls, timeout
        self.limiter, self.sock, self.f, self.group = limiter, None, None, None

    # -- connection -------------------------------------------------------
    def connect(self):
        self.close()
        s = socket.create_connection((self.host, self.port), timeout=self.timeout)
        if self.tls:
            s = ssl.create_default_context().wrap_socket(s, server_hostname=self.host)
        self.sock, self.f, self.group = s, s.makefile("rb"), None
        code, line = self._resp()
        if code not in (200, 201):
            raise Transient("greeting: " + line)
        self._cmd("MODE READER")
        self._resp()  # 200/201, or 5xx on servers that do not need it

    def close(self):
        if self.sock:
            try:
                self.sock.sendall(b"QUIT\r\n")
            except OSError:
                pass
            try:
                self.sock.close()
            except OSError:
                pass
        self.sock = self.f = self.group = None

    # -- protocol primitives ----------------------------------------------
    def _cmd(self, line):
        self.limiter.wait()
        try:
            self.sock.sendall(line.encode("ascii") + b"\r\n")
        except OSError as e:
            raise Transient("send: %s" % e)

    def _readline(self):
        try:
            l = self.f.readline(MAX_LINE + 1)
        except (OSError, socket.timeout) as e:
            raise Transient("recv: %s" % e)
        if not l:
            raise Transient("connection closed by server")
        if not l.endswith(b"\n"):
            raise Transient("a line of more than %d bytes, or one cut short" % MAX_LINE)
        return l

    def _resp(self):
        line = self._readline().rstrip(b"\r\n").decode("utf-8", "replace")
        if len(line) < 3 or not line[:3].isdigit():
            raise Transient("bad response: %r" % line[:80])
        code = int(line[:3])
        if code in (400, 403, 480, 502):
            # 400 service unavailable / 502 access refused / 480 auth required
            raise Transient("server refused (%s)" % line, parse_wait(line[3:]))
        return code, line

    def _multiline(self):
        out, size = [], 0
        while True:
            l = self._readline()
            if l in (b".\r\n", b".\n"):
                return out
            size += len(l)
            if size > MAX_REPLY:
                raise Transient("a reply of more than %d bytes" % MAX_REPLY)
            if l.startswith(b".."):
                l = l[1:]
            out.append(l.rstrip(b"\r\n"))

    # -- commands -----------------------------------------------------------
    def list_active(self, pattern):
        self._cmd("LIST ACTIVE " + pattern)
        code, line = self._resp()
        if code != 215:
            return {}
        groups = {}
        for raw in self._multiline():
            parts = raw.decode("utf-8", "replace").split()
            if len(parts) >= 3 and parts[1].isdigit() and parts[2].isdigit():
                groups[parts[0]] = (int(parts[2]), int(parts[1]))  # (first, last)
        return groups

    def list_newsgroups(self, pattern):
        self._cmd("LIST NEWSGROUPS " + pattern)
        code, _ = self._resp()
        if code != 215:
            return {}
        out = {}
        for raw in self._multiline():
            parts = raw.decode("utf-8", "replace").split(None, 1)
            if parts:
                out[parts[0]] = parts[1].strip() if len(parts) > 1 else ""
        return out

    def select(self, group):
        self._cmd("GROUP " + group)
        code, line = self._resp()
        if code != 211:
            raise RuntimeError(clean("cannot select %s: %s" % (group, line)))
        numbers = line.split()[1:4]
        if len(numbers) != 3 or not all(x.isdigit() for x in numbers):
            raise RuntimeError(clean("cannot select %s: malformed reply: %s" % (group, line)))
        self.group = group
        count, first, last = (int(x) for x in numbers)
        return count, first, last

    def over(self, lo, hi):
        """Overview lines for lo..hi, [] if none, None if OVER is unsupported."""
        for verb in ("OVER", "XOVER"):
            self._cmd("%s %d-%d" % (verb, lo, hi))
            code, _ = self._resp()
            if code == 224:
                return self._multiline()
            if code in (420, 423):
                return []
            if code not in (500, 501):
                return None
        return None

    def article(self, n):
        self._cmd("ARTICLE %d" % n)
        code, line = self._resp()
        if code == 220:
            return b"\n".join(self._multiline()) + b"\n"
        if code in (423, 430):
            return None
        raise Transient("ARTICLE %d: %s" % (n, line))


class Session:
    """Wraps NNTP calls with reconnect, server-requested waits and backoff."""

    def __init__(self, nntp, max_failures, logfh):
        self.nntp, self.max_failures, self.logfh = nntp, max_failures, logfh
        self.failures, self.want_group = 0, None

    def call(self, fn, *args):
        while True:
            try:
                if self.nntp.sock is None:
                    self.nntp.connect()
                if self.want_group and self.nntp.group != self.want_group:
                    self.nntp.select(self.want_group)
                result = fn(*args)
                self.failures = 0
                return result
            except (Transient, OSError) as e:
                self.nntp.close()
                wait = getattr(e, "retry_after", None)
                if wait is not None:
                    wait = max(0.0, wait)
                    if not wait <= MAX_WAIT:
                        # Asked to stay away for longer than a run should
                        # sleep. Coming back early would break the server's
                        # limit, so the wait is not shortened: stop instead.
                        raise SystemExit(clean(
                            "the server asks for a wait of %s (%s); stopping. Run the "
                            "same command again after that time to resume."
                            % (fmt_dur(min(wait, 1e12)), e)))
                    log("rate limited (%s); sleeping %.0fs as requested"
                        % (e, wait + 1), self.logfh)
                    time.sleep(wait + 1)
                    continue
                self.failures += 1
                if self.failures >= self.max_failures:
                    raise SystemExit(clean("giving up after %d consecutive failures: %s"
                                           % (self.failures, e)))
                delay = min(900, 15 * 2 ** (self.failures - 1)) * random.uniform(1, 1.3)
                log("transient error (%s); retry %d/%d in %.0fs"
                    % (e, self.failures, self.max_failures, delay), self.logfh)
                time.sleep(delay)


def atomic_write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


def safe(name):
    return re.sub(r"[^A-Za-z0-9._+-]", "_", name)


def fmt_dur(sec):
    sec = int(sec)
    d, sec = divmod(sec, 86400); h, sec = divmod(sec, 3600); m = sec // 60
    return ("%dd " % d if d else "") + "%dh%02dm" % (h, m)


class Progress:
    """What is left to fetch and how fast it is going, for an ETA that keeps up.

    The speed is that of the last WINDOW seconds, not of the whole run, so the
    ETA follows the server as it speeds up, slows down or makes the run wait.
    """

    WINDOW = 600.0

    def __init__(self, todo):
        # todo: for each group, the articles it has that are not cached yet
        self.todo, self.done, self.samples = dict(todo), 0, collections.deque()

    def step(self, group):
        """One article of the group was asked for: stored, or found missing."""
        self.done += 1
        self.todo[group] = max(0, self.todo[group] - 1)
        if not self.samples:  # the clock starts at the first answer
            self.samples.append((time.monotonic(), self.done))

    def finish(self, group):
        """The group is complete, whatever the count said beforehand."""
        self.todo[group] = 0

    def report(self):
        """Speed, articles left and ETA as text, measured now."""
        now = time.monotonic()
        self.samples.append((now, self.done))
        # Keep one sample from before the window, so the speed covers all of it.
        while len(self.samples) > 2 and self.samples[1][0] <= now - self.WINDOW:
            self.samples.popleft()
        then, done_then = self.samples[0]
        rate = (self.done - done_then) / (now - then) if now > then else 0.0
        left = sum(self.todo.values())
        if rate <= 0:
            return "%.2f/s, ~%d left, ETA unknown" % (rate, left)
        eta = left / rate
        return "%.2f/s, ~%d left, ETA %s (%s)" % (
            rate, left, fmt_dur(eta), time.strftime("%a %H:%M", time.localtime(time.time() + eta)))


def main():
    ap = argparse.ArgumentParser(description="Mirror BSD mailing lists from Gmane NNTP, politely.")
    ap.add_argument("--server", default="news.gmane.io")
    ap.add_argument("--port", type=int, default=None, help="default 119, or 563 with --tls")
    ap.add_argument("--tls", action="store_true", help="use NNTPS")
    ap.add_argument("--out", default=os.environ.get("FETCH_OUT"), help="output directory")
    ap.add_argument("--interval", type=float, default=0.0,
                    help="optional fixed pause between NNTP commands (default 0: full speed)")
    ap.add_argument("--pattern", action="append", help="wildmat group pattern (repeatable); "
                    "default: " + ", ".join(PATTERNS))
    ap.add_argument("--only", help="regex: keep only matching group names")
    ap.add_argument("--exclude", help="regex: drop matching group names")
    ap.add_argument("--plan", action="store_true", help="show groups, sizes and ETA, then exit")
    ap.add_argument("--recheck", action="store_true",
                    help="ask again for articles once reported missing and for kept overviews")
    ap.add_argument("--yes", "-y", action="store_true", help="do not ask for confirmation")
    ap.add_argument("--max-articles", type=int, default=0, help="stop after N downloads (testing)")
    ap.add_argument("--max-failures", type=int, default=10)
    ap.add_argument("--timeout", type=float, default=120)
    a = ap.parse_args()

    if a.interval < 0:
        ap.error("--interval must be >= 0")
    port = a.port or (563 if a.tls else 119)
    out = os.path.abspath(a.out)
    base = os.path.join(out, "gmane")
    os.makedirs(base, exist_ok=True)
    # Articles are stored by group and number, and numbers belong to one
    # server. The archive remembers which, and refuses another.
    server_path = os.path.join(out, "server.txt")
    this_server = a.server.strip().lower()
    if os.path.exists(server_path):
        kept = open(server_path).read().strip()
        if kept != this_server:
            raise SystemExit(clean(
                "%s holds articles from %s, and article numbers differ from one server to "
                "another. Use another --out for %s." % (out, kept, this_server)))
    else:
        with open(server_path, "w") as f:
            f.write(this_server + "\n")
    logfh = open(os.path.join(out, "fetch.log"), "a")

    nntp = NNTP(a.server, port, a.tls, a.timeout, Limiter(a.interval))
    s = Session(nntp, a.max_failures, logfh)
    log("connecting to %s:%d (interval %.2fs)" % (a.server, port, a.interval), logfh)

    groups, descs = {}, {}
    for pat in a.pattern or PATTERNS:
        groups.update(s.call(nntp.list_active, pat))
        descs.update(s.call(nntp.list_newsgroups, pat))
    for g in sorted(g for g in groups if not GROUP_RE.match(g)):
        log("skipping a group whose name cannot be stored safely: %r" % g[:80], logfh)
        del groups[g]
    names = [g for g in groups
             if (not a.only or re.search(a.only, g))
             and not (a.exclude and re.search(a.exclude, g))]
    names.sort(key=lambda g: (0 if PRIORITY_RE.search(g) else 1, g))
    if not names:
        raise SystemExit("no groups matched")

    plan, total_todo = [], 0
    for g in names:
        s.want_group = None
        try:
            count, first, last = s.call(nntp.select, g)
        except RuntimeError as e:
            log("skipping: %s" % e, logfh)
            continue
        gdir = os.path.join(base, safe(g), "articles")
        have = sum(len(fs) for _, _, fs in os.walk(gdir)) if os.path.isdir(gdir) else 0
        todo = max(0, count - have)
        total_todo += todo
        plan.append((g, count, first, last, have))
    with open(os.path.join(base, "groups.tsv"), "w") as f:
        f.write("group\tfirst\tlast\tcount\tdescription\n")
        for g, count, first, last, _ in plan:
            f.write("%s\t%d\t%d\t%d\t%s\n"
                    % (clean(g), first, last, count, clean(descs.get(g, ""))))

    print("\n%-45s %10s %10s  %s" % ("group", "articles", "cached", "description"))
    for g, count, first, last, have in plan:
        print("%-45s %10d %10d  %s" % (clean(g), count, have, clean(descs.get(g, ""))[:50]))
    requests = total_todo + sum((p[3] - p[2]) // CHUNK + 1 for p in plan)
    if a.interval > 0:
        eta = "ETA at least ~%s at %.2fs/request" % (fmt_dur(requests * a.interval * 1.125), a.interval)
    else:
        eta = ("full speed; the ETA depends on the server and any rate-limit waits, "
               "and is shown as the download goes on")
    print("\n%d groups, ~%d articles to fetch, ~%d requests, %s"
          % (len(plan), total_todo, requests, eta))
    print("group list written to %s" % os.path.join(base, "groups.tsv"))
    if a.plan:
        nntp.close(); return
    if not a.yes:
        if not sys.stdin.isatty():
            raise SystemExit("refusing to start without --yes when stdin is not a terminal")
        if input("Start downloading? [y/N] ").strip().lower() not in ("y", "yes"):
            nntp.close(); return

    fetched = 0
    progress = Progress({p[0]: max(0, p[1] - p[4]) for p in plan})
    try:
        for g, count, first, last, _ in plan:
            if count == 0 or last < first:
                progress.finish(g)
                continue
            gdir = os.path.join(base, safe(g))
            missing_path = os.path.join(gdir, "missing.txt")
            os.makedirs(gdir, exist_ok=True)
            missing = set()
            if os.path.exists(missing_path) and not a.recheck:
                missing = {int(x) for x in open(missing_path).read().split() if x.isdigit()}
            missing_fh = open(missing_path, "w" if a.recheck else "a")
            s.want_group = g
            log("== %s (%d-%d, %d articles)" % (g, first, last, count), logfh)
            for start in range(first - first % CHUNK, last + 1, CHUNK):
                lo, hi = max(first, start), min(last, start + CHUNK - 1)
                complete = start + CHUNK - 1 <= last
                ov_path = os.path.join(gdir, "overview", "%09d.tsv" % start)
                # A kept overview is used only if it holds something: an empty
                # answer may have been a refusal, and is asked for again.
                if (complete and not a.recheck and os.path.exists(ov_path)
                        and os.path.getsize(ov_path) > 0):
                    lines = open(ov_path, "rb").read().splitlines()
                else:
                    lines = s.call(nntp.over, lo, hi)
                    if lines and complete:
                        atomic_write(ov_path, b"".join(l + b"\n" for l in lines))
                if lines is None:
                    nums = range(lo, hi + 1)  # server lacks OVER: walk every number
                else:
                    nums = sorted({int(l.split(b"\t", 1)[0]) for l in lines
                                   if l.split(b"\t", 1)[0].isdigit()})
                for n in nums:
                    path = os.path.join(gdir, "articles", "%06d" % (n // CHUNK), "%d.eml" % n)
                    if n in missing or os.path.exists(path):
                        continue
                    art = s.call(nntp.article, n)
                    progress.step(g)
                    if art is None:
                        missing.add(n); missing_fh.write("%d\n" % n); missing_fh.flush()
                        continue
                    atomic_write(path, art)
                    fetched += 1
                    if fetched % 200 == 0:
                        log("%s: article %d/%d, %d fetched this run (%s)"
                            % (g, n, last, fetched, progress.report()), logfh)
                    if a.max_articles and fetched >= a.max_articles:
                        log("--max-articles reached", logfh)
                        return
            missing_fh.close()
            progress.finish(g)
            log("done %s" % g, logfh)
            s.want_group = None
        log("all groups complete; %d articles fetched this run" % fetched, logfh)
    except KeyboardInterrupt:
        log("interrupted; re-run the same command to resume (%d fetched this run)" % fetched, logfh)
        raise  # so that the run ends with status 130 and is not taken for complete
    finally:
        nntp.close()


try:
    main()
except KeyboardInterrupt:
    print("\ninterrupted", file=sys.stderr)
    sys.exit(130)
except Exception as e:
    # No traceback: it would print the server's words as they came.
    print("error: " + clean("%s: %s" % (type(e).__name__, e)), file=sys.stderr)
    sys.exit(1)
PY

out_default="$repo_root/mail-archive"
FETCH_OUT="${FETCH_OUT:-$out_default}" python3 -I "$payload" "$@"
