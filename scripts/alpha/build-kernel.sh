#!/usr/bin/env bash
# Build the PukaraBSD kernel in the builder guest.
#
#   build-kernel.sh [--config NAME] [--trees "a b"] [--prototype]
#                   [--objects "x.o y.o"]
#
# --trees "a b" builds twice, in two directories under two host names, and
# compares the results: the repeatable-build check of stage A2.
# --prototype also applies patches/prototype/ (never for anything that ships).
# --objects "x.o y.o" compiles only those objects, with no link: a quick
# check that a change compiles. It runs on a layer of its own (suffix
# -objects), so the full build's layer is not touched.
# PUKARA_SMP and PUKARA_MEMORY set the guest's processors and memory.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

config=GENERIC.MP
trees=a
prototype=no
objects=
while [ $# -gt 0 ]; do
	case $1 in
	--config) config=$2; shift 2 ;;
	--trees) trees=$2; shift 2 ;;
	--prototype) prototype=yes; shift ;;
	--objects) objects=$2; shift 2 ;;
	*) die "usage: ${0##*/} [--config NAME] [--trees \"a b\"] [--prototype] [--objects \"x.o y.o\"]" ;;
	esac
done
case $objects in
*[!A-Za-z0-9_.\ -]*) die "--objects takes object file names only: $objects" ;;
esac

"$ALPHA_DIR/fetch-release.sh" --offline source >/dev/null 2>&1 ||
    die "the release source is not verified: run fetch-release.sh source"

name=kernel-$config
[ "$prototype" = yes ] && name=$name-prototype
[ -n "$objects" ] && name=$name-objects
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
	echo "OBJECTS='$objects'"
} >"$job/job.conf"

# A layer of its own that is kept, so that the next build of the same kind
# compiles only what changed.
python3 "$ALPHA_DIR/builder.py" job "$job" --name "$name" --disk "$name" \
    --out "$job-out" --out-mb 512 ${PUKARA_SMP:+--smp "$PUKARA_SMP"} \
    ${PUKARA_MEMORY:+--memory "$PUKARA_MEMORY"}
