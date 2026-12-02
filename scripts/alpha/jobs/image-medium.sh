#!/bin/sh
# Runs as root inside the builder guest (make-image.py medium). Makes the
# PukaraBSD install medium out of two copies of OpenBSD's install image,
# which make-image.py verified and attached read-write:
#   sd3  install-pukara.img           the medium
#   sd4  install-pukara-tampered.img  the same, except that one byte of the
#                                     site set is changed after SHA256.sig was
#                                     copied: the installer must refuse it
#                                     (stage A3)
#
# On each image:
#  - partition a (FFS): everything in /$REL/$ARCH/ is replaced with our
#    release set directory, exactly as make-release.py made it (the sets,
#    SHA256, SHA256.sig). The root's /bsd and /bsd.rd, two hard links to a
#    separate copy of OpenBSD's ramdisk kernel, become two hard links to our
#    bsd.rd, so that no boot path reaches OpenBSD's installer.
#    /etc/boot.conf ("set image /$REL/$ARCH/bsd.rd") stays as it is.
#  - partition i (the EFI system partition, msdos): efi/boot/BOOTX64.EFI
#    becomes our boot loader signed for Secure Boot, and BOOTIA32.EFI, an
#    unsigned loader for 32-bit firmware that amd64 does not need, goes.
#
# Handed over beside this script:
#   job.conf      REL, ARCH, SETS (the files the signed list names), TAMPER
#                 (the set to damage on sd4), KEY_NAME
#   the sets, SHA256 and SHA256.sig, copied from build/release/$REL/$ARCH
#   BOOTX64.EFI   build/release/efi/BOOTX64.EFI
#   $KEY_NAME     the public release key (the TEST key), to check each image
#                 the way the installer will
#
# Brings back in /job/out, one directory per image (medium, tampered): the
# disklabel, /etc/boot.conf, ls -lR of /$REL/$ARCH and of the EFI system
# partition before and after, df, the sha256 of every file on both
# partitions, signify's check of the set directory, and fsck's output before
# and after; and tamper.txt (which byte, its value before and after, both
# hashes of the set).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf

IN=/job/in
OUT=/job/out
A=/tmp/image-a
E=/tmp/image-esp

log() { echo "== $(date -u +%H:%M:%S) $*"; }
die() { echo "image-medium: $*"; exit 1; }

cleanup() {
	umount $E 2>/dev/null || true
	umount $A 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p $A $E

# fsck -n exits 0 even when it finds something. What it finds on our image
# (and its exit status) may only be what it found on OpenBSD's image before
# we touched it.
fsck_record() {	# command... (output and exit status on stdout)
	"$@" 2>&1 && echo "exit 0" || echo "exit $?"
}
findings() {
	grep -v -e '^\*\* ' -e ' files, .* used, ' -e ' files, .* free ' -e '^$' "$1" |
	    sort -u || true
}
no_new_findings() {	# before after what
	findings $1 >$1.findings
	findings $2 >$2.findings
	if [ -n "$(comm -13 $1.findings $2.findings)" ]; then
		cat $1 $2
		die "fsck finds something on $3 that it did not find before"
	fi
}

# The hash of a file as signify's list has it, or nothing.
listed() {
	sed -n "s/^SHA256 ($1) = \([0-9a-f]\{64\}\)\$/\1/p" $IN/SHA256
}

for f in $SETS SHA256 SHA256.sig BOOTX64.EFI $KEY_NAME; do
	[ -f $IN/$f ] || die "$f was not handed over"
done
for f in $SETS; do
	[ -n "$(listed $f)" ] || die "$f is not in SHA256"
done
case " $SETS " in *" $TAMPER "*) ;; *) die "$TAMPER is not one of the sets" ;; esac
case " $SETS " in *" bsd.rd "*) ;; *) die "there is no bsd.rd among the sets" ;; esac

# The value of the byte at an offset, in decimal without leading zeros. Not
# od: it prints a byte as three digits ("%03u"), and a number with a leading
# zero is octal to some shells and decimal to others.
byte_at() {	# file offset
	dd if=$1 bs=1 skip=$2 count=1 2>/dev/null | hexdump -e '1/1 "%u"'
}

# The tampered image only: one byte of the set changes, in the middle of the
# file, after SHA256.sig was copied, so that the signed list still names the
# hash the set had.
tamper() {
	local f=$1 size off old new got before after
	size=$(stat -f %z $f)
	off=$((size / 2))
	before=$(sha256 -q $f)
	old=$(byte_at $f $off)
	case $old in
	[0-9]|[1-9][0-9]|[1-9][0-9][0-9]) ;;
	*) die "the byte at $off of $f reads '$old', not a number" ;;
	esac
	new=$((old ^ 1))
	printf "\\$(printf %03o $new)" | dd of=$f bs=1 seek=$off conv=notrunc 2>/dev/null
	got=$(byte_at $f $off)
	[ "$got" = "$new" ] || die "the byte at $off reads $got, not $new"
	after=$(sha256 -q $f)
	[ "$before" = "$(listed $TAMPER)" ] || die "$TAMPER did not match SHA256 before the change"
	[ "$after" != "$before" ] || die "$TAMPER has the same hash after the change"
	[ "$(cmp -l $IN/$TAMPER $f | wc -l | tr -d ' ')" = 1 ] ||
		die "not exactly one byte of $TAMPER differs from the release's"
	{
		echo "file=$REL/$ARCH/$TAMPER"
		echo "size=$size"
		echo "offset=$off"
		echo "byte_before=$old"
		echo "byte_after=$new"
		echo "sha256_before=$before"
		echo "sha256_after=$after"
	} >$OUT/tamper.txt
	log "changed byte $off of $TAMPER from $old to $new"
	cat $OUT/tamper.txt
}

image() {	# disk name [tamper]
	local disk=$1 name=$2 damage=${3:-} out=$OUT/$2 setdir image need avail f rc
	mkdir -p $out
	[ -c /dev/r${disk}c ] || (cd /dev && sh MAKEDEV $disk)
	disklabel $disk >$out/disklabel.txt 2>&1 || die "$name: disklabel $disk failed"
	grep -q '^  a: .* 4\.2BSD ' $out/disklabel.txt || die "$name: $disk has no FFS partition a"
	grep -q '^  i: .* MSDOS' $out/disklabel.txt || die "$name: $disk has no msdos partition i"
	fsck_record fsck_ffs -n -f /dev/r${disk}a >$out/fsck-a-before.txt
	fsck_record fsck_msdos -n /dev/r${disk}i >$out/fsck-i-before.txt

	# ---- partition a ----------------------------------------------------
	mount /dev/${disk}a $A
	setdir=$A/$REL/$ARCH
	[ -d $setdir ] || die "$name: no /$REL/$ARCH on $disk"
	cp $A/etc/boot.conf $out/boot.conf
	image=$(sed -n 's/^set image //p' $out/boot.conf)
	[ "$image" = "/$REL/$ARCH/bsd.rd" ] ||
		die "$name: /etc/boot.conf boots '$image', not /$REL/$ARCH/bsd.rd"
	{ echo "# ls -lRi /$REL"; (cd $A && ls -lRi $REL)
	  echo "# ls -li /"; ls -li $A
	  echo "# df -k"; df -k $A; } >$out/a-before.txt

	# The file system has about 428 KB free: everything goes before
	# anything is copied. The root's /bsd and /bsd.rd are one file.
	rm -rf $setdir
	rm -f $A/bsd $A/bsd.rd
	need=0
	for f in $SETS SHA256 SHA256.sig bsd.rd; do
		need=$((need + $(stat -f %z $IN/$f) / 1024 + 64))
	done
	need=$((need + need / 50))
	avail=$(df -k $A | awk 'NR == 2 { print $4 }')
	[ "$avail" -gt "$need" ] || die "$name: $avail KB free on partition a, $need KB needed"

	install -d -o root -g wheel -m 755 $setdir
	for f in $SETS SHA256 SHA256.sig; do
		install -o root -g wheel -m 644 $IN/$f $setdir/$f
	done
	install -o root -g wheel -m 555 $IN/bsd.rd $A/bsd.rd
	ln $A/bsd.rd $A/bsd
	[ "$(stat -f %i $A/bsd)" = "$(stat -f %i $A/bsd.rd)" ] || die "$name: /bsd is not /bsd.rd"
	if [ -n "$damage" ]; then
		tamper $setdir/$TAMPER
	fi

	# What the installer will do with the set directory.
	(cd $setdir && signify -C -p $IN/$KEY_NAME -x SHA256.sig) >$out/signify-check.txt 2>&1 &&
	    rc=0 || rc=$?
	cat $out/signify-check.txt
	if [ -z "$damage" ]; then
		[ $rc = 0 ] || die "$name: the set directory does not verify"
	else
		[ $rc != 0 ] || die "$name: the damaged set directory verifies"
		grep -qxF "$TAMPER: FAIL" $out/signify-check.txt ||
			die "$name: signify does not report $TAMPER as failed"
		[ "$(grep -c ': OK$' $out/signify-check.txt)" = "$(($(echo $SETS | wc -w) - 1))" ] ||
			die "$name: not every other set verifies"
	fi

	cmp -s $out/boot.conf $A/etc/boot.conf || die "$name: /etc/boot.conf changed"
	{ echo "# ls -lR /$REL/$ARCH"; (cd $A && ls -lR $REL/$ARCH)
	  echo "# ls -li /"; ls -li $A; } >$out/a-after.txt
	df -k $A >$out/df-a.txt
	(cd $A && find . -type f | sort | xargs sha256) >$out/sha256-a.txt
	umount $A
	fsck_record fsck_ffs -n -f /dev/r${disk}a >$out/fsck-a-after.txt
	no_new_findings $out/fsck-a-before.txt $out/fsck-a-after.txt "$name partition a"

	# ---- partition i: the EFI system partition -------------------------
	mount -t msdos /dev/${disk}i $E
	{ echo "# ls -lR"; ls -lR $E; echo "# df -k"; df -k $E; } >$out/esp-before.txt
	[ -d $E/efi/boot ] || die "$name: no efi/boot on the EFI system partition"
	# Names on msdos are case-blind; match them so.
	for f in $E/efi/boot/*; do
		case $(basename "$f" | tr a-z A-Z) in
		BOOTX64.EFI|BOOTIA32.EFI) rm -f "$f" ;;
		esac
	done
	cp $IN/BOOTX64.EFI $E/efi/boot/BOOTX64.EFI
	cmp -s $IN/BOOTX64.EFI $E/efi/boot/BOOTX64.EFI || die "$name: the loader did not land intact"
	{ echo "# ls -lR"; ls -lR $E; } >$out/esp-after.txt
	df -k $E >$out/df-i.txt
	(cd $E && find . -type f | sort | xargs sha256) >$out/sha256-i.txt
	umount $E
	fsck_record fsck_msdos -n /dev/r${disk}i >$out/fsck-i-after.txt
	no_new_findings $out/fsck-i-before.txt $out/fsck-i-after.txt "$name partition i"

	log "$name done"
	cat $out/a-after.txt $out/df-a.txt $out/esp-after.txt $out/df-i.txt
}

log "medium on sd3"
image sd3 medium
log "tampered medium on sd4"
image sd4 tampered tamper
log "done"
