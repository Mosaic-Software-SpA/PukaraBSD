#!/bin/sh
# D1, the positive control of the provenance check: on a scratch copy of
# the host class's work directory, plant a candidate the inputs do not
# hold (/usr/local/bin/desk-planted) and change the hash reported for a
# real one (/usr/local/bin/xfce4-terminal); the list step must refuse
# both and leave both out of the list.
#
# Run from the worktree's root after `desktop-hostclass.py install`, with
# PUKARA_BUILD set (. build/trials/NAME/env.sh).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
set -eu
W=$PUKARA_BUILD/work/desktop
S=$PUKARA_BUILD/work/desktop-d1-control
rm -rf "$S"; mkdir -p "$S/install-out"
cp "$W/inputs.tsv" "$W/closure.txt" "$S/"
cp "$W/install-out/vexec.manifest.old" "$W/install-out/vexec.manifest.old.sig" "$S/install-out/"
python3 - "$W/install-out/candidates.txt" "$S/install-out/candidates.txt" <<'PY'
import re, sys
entries = {}
for line in open(sys.argv[1]).read().splitlines():
    m = re.match(r"^SHA256 \((.+)\) = ([0-9a-f]{64})$", line)
    entries[m.group(1)] = m.group(2)
entries["/usr/local/bin/desk-planted"] = "ab" * 32
real = entries["/usr/local/bin/xfce4-terminal"]
entries["/usr/local/bin/xfce4-terminal"] = ("0" if real[0] != "0" else "1") + real[1:]
with open(sys.argv[2], "w") as out:
    for p in sorted(entries):
        out.write(f"SHA256 ({p}) = {entries[p]}\n")
PY
python3 scripts/alpha/desktop-hostclass.py list --work "$S" >"$S/list.out" 2>&1
grep -E 'refused|accepted' "$S/list.out"
n=$(grep -c -e 'desk-planted' -e "$(grep -o 'xfce4-terminal) = .*' "$S/install-out/candidates.txt")" "$S/list/vexec.manifest" || true)
echo "planted or changed entries in the list: $n"
[ "$n" -eq 0 ] && [ "$(grep -c '^refused: not in the verified inputs' "$S/list.out")" -eq 2 ] && echo "D1 control: PASS"
