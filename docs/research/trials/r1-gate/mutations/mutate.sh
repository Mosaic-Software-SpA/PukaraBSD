#!/usr/bin/env bash
# R1 trial: mutation testing of the boot test (the gate). The same file is on
# trial/r1-leave and trial/r1-repair, so that both gates meet the same
# mutations. Research tooling for the trial, not part of the release.
#
#   mutate.sh setup TRIAL MUT    make build/trials/TRIAL/mut/MUT and inject MUT
#   mutate.sh run TRIAL MUT      run the gate against it; MUT "none" runs the
#                                gate on the trial's own build, unchanged
#
# Both start QEMU through vmslot themselves; start them in the background.
# TRIAL is r1-leave or r1-repair, or stage1 for the main build of stage 1
# (decision BY: the repaired gate is shown to catch the same regressions
# there): its build is build/stage1/build, and build/stage1/src is a link to
# the worktree whose scripts made that image.
#
# Each mutation breaks one property the gate claims to check (see the test
# plans in ../opt1-repair and ../opt2-leave):
#   M1   gate:check-immutable missing from the image (a step skipped)
#   M2a  mtools missing from PATH
#   M2b  mtools present, but the Secure Boot test disk cannot be made
#   M3   the vexec probe refused for the wrong reason (made on noexec /tmp)
#   M4   vexec in report mode, not enforce
#   M4c  one refusal in vexec-test.sh made by noexec (EACCES), so not
#        counted: the old closing check (at least 7) still holds
#   M5   the broker says NOT confined on OpenBSD (a wrapper, listed)
#   M6   mkfifo fails, so the snapshot store's fifo check cannot run
#   M7   the cell checks of rules 1, 6 and 7 run outside every cell
#
# A mutation build directory, build/trials/TRIAL/mut/MUT/build, holds a qcow2
# layer over the trial's image, copies of the image's firmware variables,
# facts and secrets, and links to the trial's release and test keys; the
# guest part of a mutation is written into that layer only, in single-user
# mode (pkrsession.py --single-user --persist). The shared build/ and the
# trial's own image are only read. src/ beside build/ links to the trial's
# worktree, where pkrsession.py looks for the alpha scripts. Every run
# appends a line to build/trials/TRIAL/mut/runs.tsv: time, trial, mutation,
# exit status, details log, output file.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# The repository's root, absolute: qemu-img reads a layer's backing file
# relative to the layer, not to the current directory.
REPO=$(cd "$HERE/../../../../.." && pwd)
BIN=$REPO/build/trials/bin
usage() { echo "usage: mutate.sh setup|run r1-leave|r1-repair|stage1 M1|M2a|M2b|M3|M4|M4c|M5|M6|M7|none" >&2; exit 64; }
[ $# -eq 3 ] || usage
cmd=$1 trial=$2 mut=$3
case $trial in r1-leave|r1-repair|stage1) ;; *) usage ;; esac
case $mut in M1|M2a|M2b|M3|M4|M4c|M5|M6|M7|none) ;; *) usage ;; esac
T=$REPO/build/trials/$trial
[ "$trial" != stage1 ] || T=$REPO/build/stage1
SRC=$T/src
M=$T/mut/$mut
B=$M/build
IN_GUEST=" M1 M4 M4c M5 M6 M7 "

setup() {
	[ "$mut" != none ] || usage
	[ ! -e "$M" ] || { echo "mutate.sh: $M exists" >&2; exit 1; }
	mkdir -p "$B/images" "$B/logs" "$B/work" "$M/payload"
	ln -s ../../src "$M/src"
	qemu-img create -q -f qcow2 -F qcow2 -b "$T/build/images/pukara.qcow2" "$B/images/pukara.qcow2"
	cp -a "$T/build/images/pukara-vars.fd" "$T/build/images/pukara-image.txt" "$B/images/"
	cp -a "$T/build/images/pukara-secrets" "$B/images/"
	ln -s "$T/build/release" "$B/release"
	ln -s "$T/build/test-keys" "$B/test-keys"
	case $mut in
	M2a)
		mkdir "$M/bin"
		for tool in qemu-system-x86_64 qemu-img sbverify virt-fw-vars; do
			ln -s "$(command -v $tool)" "$M/bin/$tool"
		done
		echo "M2a: PATH will hold only $(ls "$M/bin" | tr '\n' ' ')" ;;
	M2b)
		mkdir "$M/bin"
		printf '#!/bin/sh\necho "mformat: R1 mutation M2b: the disk cannot be made" >&2\nexit 1\n' >"$M/bin/mformat"
		chmod 755 "$M/bin/mformat"
		echo "M2b: $M/bin/mformat goes first in PATH" ;;
	M3)
		sed 's|/usr/pukara/test-work|/tmp/pukara-test-work|g' "$SRC/scripts/alpha/boot-test.py" >"$M/boot-test-M3.py"
		diff "$SRC/scripts/alpha/boot-test.py" "$M/boot-test-M3.py" >"$M/boot-test-M3.diff" || true
		n=$(grep -c '^>' "$M/boot-test-M3.diff" || true)
		cat "$M/boot-test-M3.diff"
		[ "$n" -gt 0 ] || { echo "mutate.sh: M3 changed nothing" >&2; exit 1; }
		echo "M3: $n lines of the gate's copy name /tmp/pukara-test-work (noexec) instead of /usr/pukara/test-work" ;;
	M5)
		cp "$HERE/M5-broker-wrapper.sh" "$M/payload/pukara-broker.wrapper"
		list=$T/build/release/report/vexec.manifest
		cp "$list" "$M/payload/vexec.manifest.orig"
		wrapper=$(sha256sum "$M/payload/pukara-broker.wrapper" | cut -d ' ' -f 1)
		real=$(sed -n 's|^SHA256 (/usr/pukara/bin/pukara-broker) = \([0-9a-f]\{64\}\)$|\1|p' "$list")
		[ -n "$real" ] || { echo "mutate.sh: the broker is not on $list" >&2; exit 1; }
		{
			sed "s|^SHA256 (/usr/pukara/bin/pukara-broker) = .*|SHA256 (/usr/pukara/bin/pukara-broker) = $wrapper|" "$list"
			echo "SHA256 (/usr/pukara/bin/pukara-broker.real) = $real"
		} >"$M/payload/vexec.manifest"
		signify-openbsd -S -s "$T/build/test-keys/pukara-test-release.sec" \
			-m "$M/payload/vexec.manifest" -x "$M/payload/vexec.manifest.sig"
		signify-openbsd -V -q -p "$T/build/test-keys/pukara-test-release.pub" \
			-m "$M/payload/vexec.manifest" -x "$M/payload/vexec.manifest.sig"
		echo "M5: list of $(wc -l <"$M/payload/vexec.manifest") lines, signed and verified;" \
			"wrapper $wrapper, broker $real" ;;
	esac
	if [[ $IN_GUEST == *" $mut "* ]]; then
		set +e
		PUKARA_BUILD=$B "$BIN/vmslot" python3 "$BIN/pkrsession.py" --single-user --persist \
			--in "$M/payload" --label "r1-$trial-$mut" --timeout-scale 3 "$HERE/guest/$mut.sh" \
			>"$M/setup.out" 2>&1
		st=$?
		set -e
		cat "$M/setup.out"
		[ "$st" = 0 ] || { echo "mutate.sh: the guest part of $mut failed (exit $st)" >&2; exit 1; }
	fi
	echo "mutate.sh: $mut ready in $M"
}

run() {
	local build=$B
	local -a envs=() gate=("$SRC/scripts/alpha/boot-test.py")
	if [ "$mut" = none ]; then
		build=$T/build
	elif [ ! -d "$B" ]; then
		echo "mutate.sh: no $B: run setup first" >&2
		exit 1
	fi
	case $mut in
	M2a) envs=(env "PATH=$M/bin") ;;
	M2b) envs=(env "PATH=$M/bin:$PATH") ;;
	M3) envs=(env "PYTHONPATH=$SRC/scripts/alpha"); gate=("$M/boot-test-M3.py") ;;
	esac
	mkdir -p "$T/mut"
	local out=$T/mut/run-$mut-$(date -u +%Y%m%dT%H%M%SZ).out
	set +e
	(cd "$SRC" && PUKARA_BUILD=$build "$BIN/vmslot" ${envs[@]+"${envs[@]}"} \
		/usr/bin/python3 "${gate[@]}" --timeout-scale 3) >"$out" 2>&1
	local rc=$?
	set -e
	local details
	details=$(sed -n 's/^details: //p' "$out" | tail -n 1)
	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$trial" "$mut" "$rc" "$details" "$out" \
		>>"$T/mut/runs.tsv"
	tail -n 32 "$out"
	echo "mutate.sh: $trial $mut: exit $rc; details $details"
}

case $cmd in
setup) setup ;;
run) run ;;
*) usage ;;
esac
