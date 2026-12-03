#!/bin/sh
# PROTOTYPE of the alpha pass. Not to be merged as it is: see ../README.md.
# SPDX-License-Identifier: ISC
#
# Smoke test of pukara-snap. $1 is the path of the built binary.
# Plain POSIX sh (OpenBSD's /bin/sh, dash) and POSIX utilities only.
# Works in a temporary directory. Exit 0 only if every check passed.

set -u

bin=${1:-}
if [ -z "$bin" ]; then
    echo "usage: sh smoke.sh PATH-TO-pukara-snap" >&2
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

tmp=$(mktemp -d "${TMPDIR:-/tmp}/pukara-snap-smoke.XXXXXXXXXX") || exit 1
failed=0

cleanup() {
    chmod -R u+rwx "$tmp" 2>/dev/null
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

store=$tmp/store
ws=$tmp/ws
snap() {
    "$bin" --store "$store" "$@"
}

# is_id TEXT: true if TEXT is 64 lower-case hexadecimal digits.
is_id() {
    case $1 in
        *[!0-9a-f]* | "") return 1 ;;
    esac
    [ "${#1}" -eq 64 ]
}

# A small tree: nested directories, an empty file, a file of several
# chunks, odd names, a symlink, modes.
mkdir -p "$ws/src/deep" "$ws/name with space"
printf 'hello\n' > "$ws/README"
printf 'fn main() {}\n' > "$ws/src/main.rs"
printf 'deep\n' > "$ws/src/deep/file"
: > "$ws/empty"
awk 'BEGIN { for (i = 0; i < 20000; i++) print "line", i, i * i }' > "$ws/big"
printf 'dash\n' > "$ws/name with space/-dash"
ln -s src/main.rs "$ws/link"
chmod 750 "$ws/src"
chmod 640 "$ws/README"
chmod 755 "$ws/src/main.rs"
cp -R -P -p "$ws" "$tmp/saved"

# First snapshot.
out=$(snap take smoke "$ws" "first" 2> "$tmp/take.err")
rc=$?
id1=$(printf '%s\n' "$out" | sed -n 's/^snapshot //p')
if [ "$rc" -eq 0 ] && is_id "$id1"; then
    ok "first snapshot: $id1"
else
    fail "first snapshot: $out $(cat "$tmp/take.err")"
    exit 1
fi

confinement=$(grep 'confinement: ' "$tmp/take.err" | head -n 1)
if [ "$(uname -s)" = OpenBSD ]; then
    case $confinement in
        *"confinement: confined"*) ok "$confinement" ;;
        *) fail "on OpenBSD take must be confined, it says: $confinement" ;;
    esac
else
    case $confinement in
        *"confinement: NOT confined"*) ok "$confinement" ;;
        *) fail "off OpenBSD take must say it is NOT confined, it says: $confinement" ;;
    esac
fi

# A change, then the second snapshot.
printf 'one more line\n' >> "$ws/README"
printf 'new\n' > "$ws/src/new-file"
rm "$ws/src/deep/file"
out=$(snap take smoke "$ws" "second, after a change" 2> /dev/null)
id2=$(printf '%s\n' "$out" | sed -n 's/^snapshot //p')
if is_id "$id2" && [ "$id2" != "$id1" ]; then
    ok "second snapshot after a change has another id: $id2"
else
    fail "second snapshot: $out"
fi

# The same state again: the same id, and nothing new in the store.
out=$(snap take smoke "$ws" "third, nothing changed" 2> /dev/null)
id3=$(printf '%s\n' "$out" | sed -n 's/^snapshot //p')
case $out in
    *" new-chunks 0 "*) new=0 ;;
    *) new=some ;;
esac
if [ "$id3" = "$id2" ] && [ "$new" = 0 ]; then
    ok "an unchanged tree gives the same id and adds no chunk"
else
    fail "third snapshot: $out"
fi

# list
out=$(snap list smoke 2> /dev/null)
rc=$?
lines=$(printf '%s\n' "$out" | grep -c .)
first_line=$(printf '%s\n' "$out" | head -n 1)
last_line=$(printf '%s\n' "$out" | tail -n 1)
case "$first_line/$last_line" in
    "$id1 "*"label=first/$id2 "*) in_order=yes ;;
    *) in_order=no ;;
esac
if [ "$rc" -eq 0 ] && [ "$lines" -eq 3 ] && [ "$in_order" = yes ]; then
    ok "list shows the three snapshots, oldest first"
else
    fail "list: $out"
fi

# verify and check
if snap verify smoke "$id1" > /dev/null 2>&1 && snap verify smoke "$id2" > /dev/null 2>&1; then
    ok "both snapshots verify"
else
    fail "verify: $(snap verify smoke "$id1" 2>&1) $(snap verify smoke "$id2" 2>&1)"
fi
if out=$(snap check smoke 2> /dev/null); then
    ok "the index chain verifies: $(printf '%s\n' "$out" | cut -c 1-40)..."
else
    fail "check: $out"
fi

# Restore the FIRST snapshot and compare with the copy saved before the change.
if snap restore smoke "$id1" "$tmp/restored" > /dev/null 2> "$tmp/restore.err"; then
    if diff -r "$tmp/saved" "$tmp/restored" > "$tmp/diff.out" 2>&1; then
        ok "the first snapshot restores to the tree as it was (diff -r)"
    else
        fail "the restored tree differs: $(cat "$tmp/diff.out")"
    fi
else
    fail "restore: $(cat "$tmp/restore.err")"
fi
if [ -h "$tmp/restored/link" ]; then
    ok "the symlink came back as a symlink"
else
    fail "the symlink did not come back as a symlink"
fi
modes="$(ls -ld "$tmp/restored/src" | cut -c 1-10) $(ls -l "$tmp/restored/README" | cut -c 1-10) $(ls -l "$tmp/restored/src/main.rs" | cut -c 1-10)"
if [ "$modes" = "drwxr-x--- -rw-r----- -rwxr-xr-x" ]; then
    ok "modes came back: $modes"
else
    fail "modes: $modes"
fi

# Refusals.
if snap restore smoke "$id1" "$tmp/restored" > /dev/null 2>&1; then
    fail "a restore into a directory that is not empty was accepted"
else
    ok "a restore into a directory that is not empty is refused"
fi
if snap restore other "$id1" "$tmp/from-other" > /dev/null 2>&1 || [ -e "$tmp/from-other" ]; then
    fail "a snapshot of one cell was restored under the name of another"
else
    ok "a snapshot of cell smoke cannot be restored as cell other"
fi

if mkfifo "$ws/a-fifo" 2> "$tmp/mkfifo.err"; then
    out=$(snap take smoke "$ws" "with a fifo" 2>&1)
    rc=$?
    case $out in
        *a-fifo*) named=yes ;;
        *) named=no ;;
    esac
    if [ "$rc" -ne 0 ] && [ "$named" = yes ]; then
        ok "a fifo in the workspace fails the snapshot and is named"
    else
        fail "a fifo in the workspace: $out"
    fi
    rm "$ws/a-fifo"
else
    # A check that cannot run is not passed.
    fail "mkfifo failed, so the fifo check could not run: $(cat "$tmp/mkfifo.err")"
fi

# The same tree as another cell: stored again, in that cell's own directory.
out=$(snap take other "$ws" "another cell" 2> /dev/null)
case $out in
    *" new-chunks 0 "* | "") shared=yes ;;
    *) shared=no ;;
esac
if [ "$shared" = no ] && [ -d "$store/other/chunks" ]; then
    ok "another cell with the same tree stores its own chunks"
else
    fail "another cell: $out"
fi

# Change one byte of one chunk that the first snapshot names.
manifest=$store/smoke/manifests/$(printf '%s' "$id1" | cut -c 1-2)/$id1
hash=$(grep '^f ' "$manifest" | grep -v ' -$' | head -n 1 | cut -d ' ' -f 6 | cut -d , -f 1)
chunk=$store/smoke/chunks/$(printf '%s' "$hash" | cut -c 1-2)/$hash
if is_id "$hash" && [ -f "$chunk" ]; then
    chmod u+w "$chunk"
    printf '\377' | dd of="$chunk" bs=1 count=1 conv=notrunc 2> /dev/null
    out=$(snap verify smoke "$id1" 2>&1)
    rc=$?
    case $out in
        *"does not match its name"*) said=yes ;;
        *) said=no ;;
    esac
    if [ "$rc" -ne 0 ] && [ "$said" = yes ]; then
        ok "one changed byte in a chunk: verify fails and names the chunk"
    else
        fail "verify of a damaged store: $out"
    fi
    if snap restore smoke "$id1" "$tmp/damaged" > /dev/null 2>&1; then
        fail "a restore from a damaged store reported success"
    else
        ok "a restore from the damaged store fails"
    fi
    if snap verify other "$(printf '%s\n' "$(snap list other 2> /dev/null)" | head -n 1 | cut -d ' ' -f 1)" > /dev/null 2>&1; then
        ok "the other cell's copy is untouched and verifies"
    else
        fail "the other cell does not verify"
    fi
else
    fail "could not find a chunk of the first snapshot to damage (manifest $manifest)"
fi

if [ "$failed" -eq 0 ]; then
    echo "pukara-snap smoke test: all checks passed"
    exit 0
fi
echo "pukara-snap smoke test: FAILED"
exit 1
