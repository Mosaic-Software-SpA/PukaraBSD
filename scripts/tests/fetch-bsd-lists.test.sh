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
# once and asks for one second), two-waits (refuses GROUP once with a
# reply that names two durations), slow (never answers ARTICLE). The modes
# for a server that lies or misbehaves: late-refuse (two groups; GROUP is
# answered twice and refused from then on, with escape sequences),
# odd-names (the list also holds names that are no directory names),
# bad-numbers (GROUP answers with a word where a number belongs),
# endless-line and endless-reply (more bytes than any reply may have), and
# three with 1200 numbers of which only 2, 3 and 1001 exist: big (honest),
# big-no-over (OVER says there is nothing) and big-no-article (ARTICLE
# says there is nothing).
cat >"$T/server.py" <<'EOF'
import os, socket, sys, threading, time
d = sys.argv[1]
ESC = "\x1b[2J\x1b]52;c;ZXZpbA==\x07"
refused = []
selected = []
BIG = (2, 3, 1001)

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
        last = 450 if m == "many" else 1200 if m.startswith("big") else 3
        if verb == "MODE":
            send("200 ok")
        elif cmd.upper().startswith("LIST ACTIVE"):
            send("215 list")
            if m == "endless-line":
                conn.sendall(b"x" * (3 << 20))
                time.sleep(600)
            if m == "odd-names":
                for name in ("..", ".", "a/b", "-x", "\u00e9t\u00e9"):
                    # a line that begins with a dot is sent with one more
                    send("%s%s 3 1 y" % ("." if name.startswith(".") else "", name))
            if m == "late-refuse":
                send("test.other 3 1 y")
            send("test.group %d 1 y" % last); send(".")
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
            elif m == "two-waits" and not refused:
                refused.append(1)
                send("400 rate: 1 second per request; retry after 3 seconds")
            elif m == "refuse":
                send("411 " + ESC + "no such group, says the server")
            elif m == "late-refuse" and len(selected) >= 2:
                send("411 " + ESC + "gone, says the server")
            elif m == "bad-numbers":
                send("211 many 1 3 test.group")
            elif m.startswith("big"):
                send("211 %d 1 %d test.group" % (len(BIG), last))
            else:
                selected.append(1)
                send("211 %d 1 %d test.group" % (last, last))
        elif verb in ("OVER", "XOVER"):
            lo, hi = (int(x) for x in cmd.split()[1].split("-"))
            if m == "big-no-over":
                send("423 no articles in that range")
                continue
            send("224 overview")
            for n in range(max(1, lo), min(last, hi) + 1):
                if m.startswith("big") and n not in BIG:
                    continue
                send("%d\tsubject\tauthor\tdate\t<%d@test>\t\t10\t1" % (n, n))
            send(".")
        elif verb == "ARTICLE":
            if m == "slow":
                time.sleep(600)
            if m == "big-no-article":
                send("430 no such article")
                continue
            send("220 %s article" % cmd.split()[1])
            if m == "endless-reply":
                block = (b"y" * 1022 + b"\r\n") * 1024
                for _ in range(70):
                    conn.sendall(block)
                time.sleep(600)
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
check "a two-day wait stops the run with a failure"  sh -c "[ $rc -ne 0 ] && [ $rc -ne 130 ]"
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

SECONDS=0
run two-waits "$T/q" --yes
check "a reply that names two durations: the run goes on" sh -c "[ $rc -eq 0 ] && [ $(find "$T/q/gmane" -name '*.eml' | wc -l) -eq 3 ]"
check "after the longer of the two"                 grep -q 'sleeping 4s as requested' "$T/q/fetch.log"
check "which it really waited"                      [ "$SECONDS" -ge 4 ]

# --- an archive belongs to one server
check "the archive notes its server"                [ "$(cat "$T/c/server.txt")" = 127.0.0.1 ]
before=$(find "$T/c" -type f | sort | xargs cksum)
run plain "$T/c" --yes --server localhost
check "another server with the same output directory is refused" sh -c "[ $rc -ne 0 ] && [ $rc -ne 130 ]"
check "and the reason names both servers"           grep -q 'holds articles from 127.0.0.1.*another --out for localhost' "$T/out"
check "and nothing in the archive is changed"       [ "$(find "$T/c" -type f | sort | xargs cksum)" = "$before" ]
run plain "$T/c" --yes
check "the same server is accepted again"           [ "$rc" -eq 0 ]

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

# --- a server that misbehaves after the plan, or sends more than a reply may hold
stored() { find "$1" -name '*.eml' | wc -l; }
run late-refuse "$T/i" --yes
check "a group refused during the download ends the run with a failure" sh -c "[ $rc -ne 0 ] && [ $rc -ne 130 ]"
check "in one line that names the group"             grep -q '^error: RuntimeError: cannot select test' "$T/out"
check "with no traceback"                           sh -c "! grep -q Traceback '$T/out'"
check "and without the server's escape sequences"   no_controls "$T/out"
run bad-numbers "$T/j" --plan
check "a word where a number belongs: the group is skipped" sh -c "[ $rc -eq 0 ] && grep -q 'malformed reply' '$T/out' && ! grep -q Traceback '$T/out'"
SECONDS=0
run endless-line "$T/k" --yes --max-failures 1
check "a line without end stops the run"            sh -c "[ $rc -ne 0 ] && [ $rc -ne 130 ]"
check "because of its length, not after a timeout"  grep -q 'a line of more than 1048576 bytes' "$T/out"
check "at once"                                     [ "$SECONDS" -lt 4 ]
run endless-reply "$T/l" --yes --max-failures 1
check "an article without end stops the run"        sh -c "[ $rc -ne 0 ] && [ $rc -ne 130 ]"
check "because of its size"                         grep -q 'a reply of more than 67108864 bytes' "$T/out"
check "and nothing of it is stored"                 [ "$(stored "$T/l")" -eq 0 ]

# --- names in the server's list that are no directory names
run odd-names "$T/m" --yes
check "a list with odd names: the run ends well"     [ "$rc" -eq 0 ]
check "the honest group is stored"                  [ "$(stored "$T/m/gmane/test.group")" -eq 3 ]
check "nothing is written beside the archive's tree" [ "$(find "$T/m" -mindepth 1 -maxdepth 1 | sort | tr '\n' ' ')" = "$T/m/fetch.log $T/m/gmane $T/m/server.txt " ]
check "nor into the tree's own top"                 [ "$(find "$T/m/gmane" -mindepth 1 -maxdepth 1 | sort | tr '\n' ' ')" = "$T/m/gmane/groups.tsv $T/m/gmane/test.group " ]
check "each odd name is reported as skipped"        [ "$(grep -c 'skipping a group whose name' "$T/m/fetch.log")" -eq 5 ]

# --- a run that was lied to does not leave gaps for good
run big-no-over "$T/n" --yes
check "told there is nothing, a run stores nothing"  sh -c "[ $rc -eq 0 ] && [ $(stored "$T/n") -eq 0 ]"
check "and keeps no empty overview"                 [ -z "$(find "$T/n" -path '*/overview/*' -size 0)" ]
run big "$T/n" --yes
check "the next honest run fetches all of it"       [ "$(stored "$T/n")" -eq 3 ]
# An empty overview kept by an earlier version of the script is not believed.
mkdir -p "$T/p/gmane/test.group/overview"
: > "$T/p/gmane/test.group/overview/000000000.tsv"
run big "$T/p" --yes
check "an empty overview left by an older run is asked for again" [ "$(stored "$T/p")" -eq 3 ]
run big-no-article "$T/o" --yes
check "told each article is gone, a run stores nothing" sh -c "[ $rc -eq 0 ] && [ $(stored "$T/o") -eq 0 ]"
run big "$T/o" --yes
check "those articles are not asked for again"      [ "$(stored "$T/o")" -eq 0 ]
run big "$T/o" --yes --recheck
check "until --recheck asks again"                  [ "$(stored "$T/o")" -eq 3 ]
check "and forgets what was noted as missing"       [ ! -s "$T/o/gmane/test.group/missing.txt" ]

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
