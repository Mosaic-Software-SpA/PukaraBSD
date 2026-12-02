#!/usr/bin/env bash
# Build the PukaraBSD kernel in the builder guest.
#
#   build-kernel.sh [--config NAME] [--trees "a b"] [--prototype]
#
# --trees "a b" builds twice, in two directories under two host names, and
# compares the results: the repeatable-build check of stage A2.
# --prototype also applies patches/prototype/ (never for anything that ships).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

config=GENERIC.MP
trees=a
prototype=no
while [ $# -gt 0 ]; do
	case $1 in
	--config) config=$2; shift 2 ;;
	--trees) trees=$2; shift 2 ;;
	--prototype) prototype=yes; shift ;;
	*) die "usage: ${0##*/} [--config NAME] [--trees \"a b\"] [--prototype]" ;;
	esac
done

"$ALPHA_DIR/fetch-release.sh" --offline source >/dev/null 2>&1 ||
    die "the release source is not verified: run fetch-release.sh source"

name=kernel-$config
[ "$prototype" = yes ] && name=$name-prototype
job=$WORK/$name
rm -rf "$job" "$job-out"
mkdir -p "$job"
cp "$ALPHA_DIR/jobs/kernel.sh" "$job/job.sh"
cp "$DL/sys.tar.gz" "$UPSTREAM/SHA256.lock" "$job/"
[ -s "$DL/errata-$REL.tar.gz" ] && cp "$DL/errata-$REL.tar.gz" "$job/errata.tar.gz"
tar -C "$ROOT" --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime=@0 -cf "$job/patches.tar" patches
{
	cat "$ALPHA_DIR/alpha.conf"
	echo "REL=$REL"
	echo "RELN=$RELN"
	echo "CONFIG=$config"
	echo "TREES='$trees'"
	echo "PROTOTYPE=$prototype"
} >"$job/job.conf"

# A layer of its own that is kept, so that the next build of the same kind
# compiles only what changed.
python3 "$ALPHA_DIR/builder.py" job "$job" --name "$name" --disk "$name" \
    --out "$job-out" --out-mb 512 ${PUKARA_SMP:+--smp "$PUKARA_SMP"}
