#!/bin/sh
# PROTOTYPE of the alpha pass. Not to be merged as it is: see ../README.md.
# SPDX-License-Identifier: ISC
#
# Smoke test of pukara-egress. $1 is the path of the built binary.
# Plain POSIX sh (OpenBSD's /bin/sh, dash). Needs no curl and no nc: the
# binary's own test helpers `probe` and `echo-server` are the client and the
# destination. Uses 127.0.0.1 only. Exit 0 only if every check passed.

set -u

bin=${1:-}
if [ -z "$bin" ]; then
    echo "usage: sh smoke.sh PATH-TO-pukara-egress" >&2
    exit 2
fi
case $bin in
    /*) ;;
    *) bin=$(pwd)/$bin ;;
esac
if [ ! -x "$bin" ]; then
    echo "FAIL: $bin is not an executable file"
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/pukara-egress-smoke.XXXXXXXXXX") || exit 1
echo_pid=
proxy_pid=
strict_pid=
failed=0

# Processes are tracked by the PID the shell gave us, never found by name.
# Not called "stop": OpenBSD's ksh has an alias of that name (kill -STOP).
stop_pid() {
    if [ -n "$1" ]; then
        kill "$1" 2>/dev/null
        wait "$1" 2>/dev/null
    fi
}

cleanup() {
    stop_pid "$echo_pid"
    stop_pid "$proxy_pid"
    stop_pid "$strict_pid"
    rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

ok() {
    echo "ok: $1"
}

fail() {
    echo "FAIL: $1"
    failed=1
}

# listening_address FILE: prints the ADDR:PORT of the "listening on" line
# that the process writes to FILE, waiting up to 20 seconds for it.
listening_address() {
    tries=0
    while [ "$tries" -lt 20 ]; do
        found=$(sed -n 's/^.*listening on //p' "$1" 2>/dev/null | head -n 1)
        if [ -n "$found" ]; then
            echo "$found"
            return 0
        fi
        sleep 1
        tries=$((tries + 1))
    done
    return 1
}

# set_allow LINE...: replaces the allow-list the way the broker's worker
# does, by writing a new file and renaming it over the old one.
set_allow() {
    : > "$tmp/allow/.smoke.allow.new"
    for line in "$@"; do
        printf '%s\n' "$line" >> "$tmp/allow/.smoke.allow.new"
    done
    mv "$tmp/allow/.smoke.allow.new" "$tmp/allow/smoke.allow"
}

# expect STATUS PROXY TARGET DESCRIPTION: one CONNECT through PROXY must be
# answered with STATUS. For 200 the probe also sends a text through the
# tunnel and must get it back.
expect() {
    want=$1
    proxy=$2
    target=$3
    what=$4
    out=$("$bin" probe --echo "smoke-test-text" "$proxy" "$target" 2>&1)
    rc=$?
    line=$(printf '%s\n' "$out" | head -n 1)
    case $line in
        "HTTP/1.1 $want "*) answered=yes ;;
        *) answered=no ;;
    esac
    if [ "$want" = 200 ]; then
        if [ "$answered" = yes ] && [ "$rc" -eq 0 ]; then
            ok "$what (200, and the text came back through the tunnel)"
        else
            fail "$what: wanted 200 and an echo, got: $out"
        fi
    else
        if [ "$answered" = yes ] && [ "$rc" -ne 0 ]; then
            ok "$what ($want)"
        else
            fail "$what: wanted $want, got: $out"
        fi
    fi
}

mkdir "$tmp/allow"

# Something to connect to.
"$bin" echo-server 127.0.0.1:0 > "$tmp/echo.out" 2> "$tmp/echo.err" &
echo_pid=$!
dest=$(listening_address "$tmp/echo.out")
if [ -z "$dest" ]; then
    fail "the echo server did not start: $(cat "$tmp/echo.err")"
    exit 1
fi
port=${dest##*:}

# A proxy for the cell "smoke" with an EMPTY allow-list. --allow-internal is
# needed only because the destination of this test is on 127.0.0.1.
: > "$tmp/allow/smoke.allow"
"$bin" serve --listen 127.0.0.1:0 --cell smoke --allow-dir "$tmp/allow" \
    --log "$tmp/egress.log" --allow-internal > "$tmp/proxy.out" 2> "$tmp/proxy.err" &
proxy_pid=$!
proxy=$(listening_address "$tmp/proxy.out")
if [ -z "$proxy" ]; then
    fail "the proxy did not start: $(cat "$tmp/proxy.err")"
    exit 1
fi
ok "proxy for cell smoke listens on $proxy; echo server on $dest"

if grep -q 'WARNING: --allow-internal is on' "$tmp/proxy.err"; then
    ok "the proxy warns loudly about --allow-internal"
else
    fail "no warning about --allow-internal on stderr"
fi

confinement=$(grep '^confinement: ' "$tmp/proxy.out" | head -n 1)
if [ "$(uname -s)" = OpenBSD ]; then
    case $confinement in
        "confinement: confined"*) ok "$confinement" ;;
        *) fail "on OpenBSD the proxy must be confined, it says: $confinement" ;;
    esac
else
    case $confinement in
        "confinement: NOT confined"*) ok "$confinement" ;;
        *) fail "off OpenBSD the proxy must say it is NOT confined, it says: $confinement" ;;
    esac
fi

expect 403 "$proxy" "$dest" "empty allow-list: the destination is refused"

set_allow "# smoke test" "$dest"
expect 200 "$proxy" "$dest" "listed destination, no restart of the proxy"
expect 403 "$proxy" "unlisted.example:443" "unlisted name is refused"
expect 403 "$proxy" "localhost:$port" "another name for the listed address is refused"
expect 403 "$proxy" "127.0.0.1:1" "another port of the listed address is refused"

# A name, so that the proxy's own resolver is used. Needs "localhost" in
# the hosts file of this system.
set_allow "$dest" "localhost:$port"
expect 200 "$proxy" "localhost:$port" "listed name, resolved by the proxy"

set_allow "$dest" "*.example.com:443"
expect 403 "$proxy" "$dest" "one malformed line: the whole list allows nothing"

set_allow "unlisted.example:443"
expect 403 "$proxy" "$dest" "line removed: refused again, no restart"

# The same list without --allow-internal: the address is loopback.
set_allow "$dest"
"$bin" serve --listen 127.0.0.1:0 --cell smoke --allow-dir "$tmp/allow" \
    --log "$tmp/strict.log" > "$tmp/strict.out" 2> "$tmp/strict.err" &
strict_pid=$!
strict=$(listening_address "$tmp/strict.out")
if [ -z "$strict" ]; then
    fail "the second proxy did not start: $(cat "$tmp/strict.err")"
else
    expect 403 "$strict" "$dest" "without --allow-internal a listed loopback address is refused"
    if grep -q 'reason=internal-address' "$tmp/strict.log"; then
        ok "that refusal is logged as internal-address"
    else
        fail "no internal-address record in the log"
    fi
fi

stop_pid "$proxy_pid"
proxy_pid=
stop_pid "$strict_pid"
strict_pid=

if out=$("$bin" check "$tmp/egress.log" 2>&1); then
    ok "the log verifies: $(printf '%s\n' "$out" | head -n 1 | cut -c 1-40)..."
else
    fail "the log does not verify: $out"
fi
if grep -q 'reason=not-listed' "$tmp/egress.log" && grep -q 'reason=allow-list-malformed' "$tmp/egress.log"; then
    ok "the log holds the refusals"
else
    fail "the refusals are not in the log"
fi
if grep -q 'smoke-test-text' "$tmp/egress.log"; then
    fail "tunnel data is in the log"
else
    ok "the log holds no tunnel data"
fi

sed 's/reason=not-listed/reason=not-listex/' "$tmp/egress.log" > "$tmp/changed.log"
if "$bin" check "$tmp/changed.log" > /dev/null 2>&1; then
    fail "a changed log still verifies"
else
    ok "a changed log does not verify"
fi

if [ "$failed" -eq 0 ]; then
    echo "pukara-egress smoke test: all checks passed"
    exit 0
fi
echo "pukara-egress smoke test: FAILED"
exit 1
