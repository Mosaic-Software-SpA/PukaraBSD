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
# Test for fetch-bsd-lists.sh. No outside network: a small NNTP server on
# the loopback address stands in for the real one and can be told to
# misbehave. It covers what the server's words may do to a terminal, how a
# stated wait is honoured, what the progress lines say is left, and what
# Ctrl-C leaves behind. It does not cover the real server, TLS, a download
# of any size, or whether the ETA comes true.
#
# Needs: python3, pgrep.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
script=$here/../fetch-bsd-lists.sh
for tool in python3 pgrep; do
	command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not installed"; exit 77; }
done

T=$(mktemp -d)
server_pid=''
cleanup() {
	[ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null || true
	rm -rf "$T"
}
trap cleanup EXIT
pass=0
fail=0
check() {
	local name=$1
	shift
	if "$@"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $name"; fi
}

# The stand-in server. One group, three articles. Its behaviour is set by
# the file "mode": many (450 articles, not three), hostile (escape
# sequences in the description and in the articles), refuse (the group is refused, with escape sequences in the
# reason), long-wait (refuses GROUP and asks for two days), short-wait (refuses GROUP
# once and asks for one second), slow (never answers ARTICLE).
cat >"$T/server.py" <<'EOF'
import os, socket, sys, threading, time
d = sys.argv[1]
ESC = "\x1b[2J\x1b]52;c;ZXZpbA==\x07"
refused = []

def mode():
    try:
        return open(os.path.join(d, "mode")).read().strip()
    except OSError:
        return ""

def serve(conn):
    f = conn.makefile("rb")
    def send(text):
        conn.sendall(text.encode("utf-8") + b"\r\n")
    send("200 ready")
    while True:
        line = f.readline()
        if not line:
            return
        cmd = line.decode("ascii", "replace").strip()
        verb = cmd.split(" ")[0].upper()
        m = mode()
        last = 450 if m == "many" else 3
        if verb == "MODE":
            send("200 ok")
        elif cmd.upper().startswith("LIST ACTIVE"):
            send("215 list"); send("test.group %d 1 y" % last); send(".")
        elif cmd.upper().startswith("LIST NEWSGROUPS"):
            send("215 list")
            send("test.group A list" + (ESC + " for testing" if m == "hostile" else " for testing"))
            send(".")
        elif verb == "GROUP":
            if m == "long-wait":
                send("400 " + ESC + "too many connections, try again in 172800 seconds")
            elif m == "short-wait" and not refused:
                refused.append(1)
                send("400 slow down, retry after 1")
            elif m == "refuse":
                send("411 " + ESC + "no such group, says the server")
            else:
                send("211 %d 1 %d test.group" % (last, last))
        elif verb in ("OVER", "XOVER"):
            send("224 overview")
            lo, hi = (int(x) for x in cmd.split()[1].split("-"))
            for n in range(max(1, lo), min(last, hi) + 1):
                send("%d\tsubject\tauthor\tdate\t<%d@test>\t\t10\t1" % (n, n))
            send(".")
        elif verb == "ARTICLE":
            if m == "slow":
                time.sleep(600)
            send("220 %s article" % cmd.split()[1])
            send("Subject: " + ESC + "kept as it came"); send(""); send("body"); send(".")
        elif verb == "QUIT":
            send("205 bye"); return
        else:
            send("500 what")

s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(8)
open(os.path.join(d, "port"), "w").write(str(s.getsockname()[1]))
while True:
    c, _ = s.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
EOF
start_server() {
	[ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null || true
	rm -f "$T/port"
	python3 -I "$T/server.py" "$T" 2>/dev/null &
	server_pid=$!
	for _ in $(seq 50); do [ -s "$T/port" ] && break; sleep 0.1; done
	port=$(cat "$T/port")
}

# run MODE OUTDIR ARGS...: output and status are left in $T/out and $rc.
run() {
	local mode=$1 out=$2
	shift 2
	echo "$mode" >"$T/mode"
	start_server
	rc=0
	"$script" --server 127.0.0.1 --port "$port" --pattern 'test.*' --out "$out" \
		--timeout 5 "$@" >"$T/out" 2>&1 </dev/null || rc=$?
}
no_controls() { ! LC_ALL=C grep -q $'[\x01-\x08\x0b-\x1f\x7f]' "$1"; }

# --- what the server says cannot reach the terminal, the log or the list
run hostile "$T/a" --plan
check "a plan run ends well"                        [ "$rc" -eq 0 ]
check "the description is shown"                    grep -q 'A list.* for testing' "$T/out"
check "without its escape sequences"                no_controls "$T/out"
check "nor do they reach the group list"            no_controls "$T/a/gmane/groups.tsv"
run refuse "$T/b" --yes
check "a refused group is skipped and the run ends well" [ "$rc" -eq 0 ]
check "the server's reason is shown"                grep -q 'no such group, says the server' "$T/out"
check "without its escape sequences"                no_controls "$T/out"
check "nor do they reach the log"                   no_controls "$T/b/fetch.log"

# --- articles are stored exactly as they came
run plain "$T/c" --yes
check "a download ends well"                        [ "$rc" -eq 0 ]
check "three articles are stored"                   [ "$(find "$T/c/gmane" -name '*.eml' | wc -l)" -eq 3 ]
check "with the server's bytes unchanged"           grep -q $'\x1b' "$T/c/gmane/test.group/articles/000000/1.eml"

# --- a stated wait is honoured, and a wait too long to sleep stops the run
SECONDS=0
run long-wait "$T/d" --yes
check "a two-day wait stops the run with a failure"  [ "$rc" -ne 0 ] && [ "$rc" -ne 130 ]
check "at once, not after a day"                    [ "$SECONDS" -lt 30 ]
check "it says how long the server asked for"       grep -q 'wait of 2d 0h00m' "$T/out"
check "and to run the command again"                grep -q 'same command again' "$T/out"
check "without the server's escape sequences"       no_controls "$T/out"
check "nothing was downloaded"                      [ -z "$(find "$T/d" -name '*.eml')" ]
SECONDS=0
run short-wait "$T/e" --yes
check "a one-second wait is slept through"          [ "$rc" -eq 0 ]
check "for at least as long as asked"               [ "$SECONDS" -ge 2 ]
check "and the log says so"                         grep -q 'rate limited' "$T/e/fetch.log"
check "then the download goes on"                   [ "$(find "$T/e/gmane" -name '*.eml' | wc -l)" -eq 3 ]

# --- each progress line says what is left and gives an ETA worked out anew
left() { grep -Eq "$1 fetched this run \\([0-9]+\\.[0-9]{2}/s, ~$2 left, ETA [0-9]+h[0-9]{2}m \\([^)]+ [0-9]{2}:[0-9]{2}\\)\\)\$" "$3"; }
run many "$T/g" --yes
check "a longer download ends well"                 [ "$rc" -eq 0 ]
check "the plan says the ETA comes with the download" grep -q 'shown as the download goes on' "$T/out"
check "after 200 of 450 articles, 250 are left"     left 200 250 "$T/out"
check "after 400, 50 are left, with a new ETA"      left 400 50 "$T/out"
check "the log has the same lines"                  left 400 50 "$T/g/fetch.log"
run many "$T/h" --yes --max-articles 200
check "a run stopped part of the way ends well"     [ "$rc" -eq 0 ]
run many "$T/h" --yes
check "the next run fetches the rest"               [ "$(find "$T/h/gmane" -name '*.eml' | wc -l)" -eq 450 ]
check "and counts only what was not cached as left" left 200 50 "$T/out"

# --- Ctrl-C ends the run with status 130
echo slow >"$T/mode"
start_server
# A command started in the background by a script ignores the interrupt
# signal, and Python keeps it ignored. The run is therefore started through
# a line that puts the signal back to its default, as it is at a terminal.
python3 -I -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
os.execv(sys.argv[1], sys.argv[1:])' "$script" --server 127.0.0.1 --port "$port" \
	--pattern 'test.*' --out "$T/f" --timeout 30 --yes >"$T/out" 2>&1 </dev/null &
bash_pid=$!
child=''
for _ in $(seq 100); do
	child=$(pgrep -P "$bash_pid" -f 'fetch-bsd-lists' 2>/dev/null | head -n 1) || child=''
	[ -n "$child" ] && grep -q '== test.group' "$T/f/fetch.log" 2>/dev/null && break
	sleep 0.1
done
check "the download was under way"                  [ -n "$child" ]
if [ -n "$child" ]; then kill -INT "$child"; else kill "$bash_pid" 2>/dev/null || true; fi
rc=0
wait "$bash_pid" || rc=$?
check "Ctrl-C ends the run with status 130"         [ "$rc" -eq 130 ]
check "the log says how to resume"                  grep -q 'interrupted; re-run the same command' "$T/f/fetch.log"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
