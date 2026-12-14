#!/usr/bin/env bash
# Make the PukaraBSD install kernel in the builder guest: our own RAMDISK_CD
# kernel holding the ramdisk of OpenBSD's bsd.rd, changed so that it trusts
# only our release key (stages A3 and A8; decisions FI, FK, FX for the
# kernel). The programs in the ramdisk stay OpenBSD's binaries.
#
#   make-ramdisk.sh [--kernel-out DIR]
#
# First build the kernel: build-kernel.sh --config RAMDISK_CD. Its output
# directory (default build/work/kernel-RAMDISK_CD-out) must hold a/bsd and
# the records of its checks, a/autoinit.txt and a/wireless.txt.
#
# In the alpha the key is the TEST key build/test-keys/pukara-test-release.pub.
# Only the public key goes into the guest. The result is
# build/work/ramdisk-out/bsd.rd, beside install.sub.diff, the listings of
# /etc/signify before and after, and removed-keys.txt.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

kout=$WORK/kernel-RAMDISK_CD-out
while [ $# -gt 0 ]; do
	case $1 in
	--kernel-out) kout=$2; shift 2 ;;
	*) die "usage: ${0##*/} [--kernel-out DIR]" ;;
	esac
done
for f in a/bsd a/bsd.sha256 a/autoinit.txt a/wireless.txt; do
	[ -s "$kout/$f" ] || die "no $kout/$f: run build-kernel.sh --config RAMDISK_CD"
done
kernel_sha=$(cat "$kout/a/bsd.sha256")
[ "$(sha256_of "$kout/a/bsd")" = "$kernel_sha" ] ||
    die "$kout/a/bsd is not the kernel its job recorded"

"$ALPHA_DIR/fetch-release.sh" --offline sets >/dev/null 2>&1 ||
    die "bsd.rd is not verified: run fetch-release.sh sets"

key_name=pukara-test-release.pub
key=$KEYS/$key_name
[ -s "$key" ] || die "no public release key at $key: run make-test-keys.sh"
head -1 "$key" | grep -q '^untrusted comment: .*public key$' ||
    die "$key does not look like a signify public key"

# This job needs no compiled tree, so it runs over the clean builder by default.
export PUKARA_BUILDER=${PUKARA_BUILDER-clean}

name=ramdisk
job=$WORK/$name
out=$WORK/$name-out
rm -rf "$job" "$out"
mkdir -p "$job"
cp "$ALPHA_DIR/jobs/ramdisk.sh" "$job/job.sh"
cp "$ALPHA_DIR/jobs/install-layout.sub" "$job/"
cp "$DL/bsd.rd" "$UPSTREAM/SHA256.lock" "$job/"
cp "$key" "$job/$key_name"
cp "$kout/a/bsd" "$job/kernel.bsd"
{
	# alpha.conf whole; the job uses PUKARA_SOURCE_DATE_EPOCH from it, the
	# date every file of the ramdisk gets. The lines after it win.
	cat "$ALPHA_DIR/alpha.conf"
	echo "REL=$REL"
	echo "RELN=$RELN"
	echo "ARCH=$ARCH"
	echo "KEY_NAME=$key_name"
	echo "KERNEL_SHA256=$kernel_sha"
} >"$job/job.conf"

python3 "$ALPHA_DIR/builder.py" job "$job" --name "$name" --out "$out" \
    --out-mb 64 --memory "${PUKARA_MEMORY:-2G}" --smp "${PUKARA_SMP:-2}" \
    --timeout 3600

cp "$kout/a/autoinit.txt" "$out/kernel-autoinit.txt"
cp "$kout/a/wireless.txt" "$out/kernel-wireless.txt"
[ -s "$out/bsd.rd" ] || die "the job brought back no bsd.rd; see $out/job.log"
note "made $out/bsd.rd ($(sha256_of "$out/bsd.rd"))"
