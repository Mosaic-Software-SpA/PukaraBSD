#!/bin/sh
# make.sh JAR_DIR WORK_DIR
#
# Makes the runs of the cell model that the boot test plays against the
# kernel (decision GV; step cell-model-replay of scripts/alpha/boot-test.py):
#
#   runs.jsonl      300 random runs of 20 steps, 100 from each of the three
#                   starting states beside a cell (J3, H3, K4), which the
#                   kernel must answer as the model does
#   control.jsonl   40 runs of the model with one rule changed on purpose
#                   (J3-InheritNext), of which the kernel must contradict
#                   at least one
#   made-from.sha256  the files the runs depend on; make-release.py refuses
#                   the runs when one of them is another file now
#
# The seeds are fixed and TLC makes random runs with one worker, so the same
# model and the same TLC (v1.8.0) give the same files byte for byte. Run it
# again whenever a file named in made-from.sha256 changes, and commit the
# three files with that change. WORK_DIR is scratch, writable by user 65534
# (TLC runs in a container: see ../run-tlc.sh).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
set -eu
[ $# -eq 2 ] || { echo "usage: make.sh JAR_DIR WORK_DIR" >&2; exit 2; }
jar_dir=$1 work=$2
here=$(cd "$(dirname "$0")" && pwd)
replay=$(cd "$here/.." && pwd)
model=$(cd "$replay/.." && pwd)
DEPTH=20

# one NAME RUNS SEED: OUT/NAME.jsonl, each run named NAME-run_N
one() {
	sh "$replay/run-tlc.sh" "$jar_dir" "$work" "$1" "$2" $DEPTH "$3" >/dev/null
	grep -q "TLC exit status 0" "$work/$1.out" || { echo "make.sh: TLC failed on $1; see $work/$1.out" >&2; exit 1; }
	python3 "$replay/mkruns.py" "$work/$1-runs" "$work/$1.raw.jsonl" >"$work/$1.mkruns.txt"
	sed "s/^{\"run\": \"run_/{\"run\": \"${1%%-*}-run_/" "$work/$1.raw.jsonl" >"$work/$1.jsonl"
	[ "$(grep -c '"run"' "$work/$1.jsonl")" = "$2" ] || { echo "make.sh: $1: not $2 runs" >&2; exit 1; }
}

one J3-deep 100 20261214
one H3-deep 100 20261215
one K4-deep 100 20261216
one J3-InheritNext 40 20261217

cat "$work/J3-deep.jsonl" "$work/H3-deep.jsonl" "$work/K4-deep.jsonl" >"$here/runs.jsonl"
cp "$work/J3-InheritNext.jsonl" "$here/control.jsonl"
[ "$(grep '"run"' "$here/runs.jsonl" | sort | uniq -d | wc -l)" -eq 0 ] || { echo "make.sh: two runs with one name" >&2; exit 1; }
(cd "$model" && sha256sum CellModel.tla MC.tla replay/Replay.tla replay/mkruns.py replay/run-tlc.sh \
    replay/cfg/J3-deep.cfg replay/cfg/H3-deep.cfg replay/cfg/K4-deep.cfg replay/cfg/J3-InheritNext.cfg \
    replay/gate/make.sh) >"$here/made-from.sha256"
echo "runs.jsonl: $(grep -c '"run"' "$here/runs.jsonl") runs; control.jsonl: $(grep -c '"run"' "$here/control.jsonl") runs"
