#!/bin/sh
# Runs as root inside the builder guest (builder.py job). Makes the PukaraBSD
# install kernel: OpenBSD's bsd.rd whose ramdisk trusts only our release key
# and installs no set that did not verify (stages A3 and A8, decision AI).
#
# Handed over beside this script:
#   job.conf      REL, RELN, ARCH, KEY_NAME (the public key's file name)
#   bsd.rd        OpenBSD's install kernel, as downloaded
#   SHA256.lock   its expected hash
#   $KEY_NAME     our public release key (in the alpha the TEST key)
#
# Brings back in /job/out: bsd.rd, install.sub.diff, signify-before.txt,
# signify-after.txt, removed-keys.txt and a few records of what was found.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf

OUT=/job/out
W=/tmp/ramdisk
MNT=/tmp/ramdisk-mnt
KEY=/etc/signify/$KEY_NAME

log() { echo "== $(date -u +%H:%M:%S) $*"; }
die() { echo "ramdisk: $*"; exit 1; }

vnd=
cleanup() {
	umount $MNT 2>/dev/null || true
	[ -n "$vnd" ] && vnconfig -u $vnd 2>/dev/null || true
}
trap cleanup EXIT

rm -rf $W $MNT
mkdir -p $W $MNT

# ---- 1. the input -----------------------------------------------------------
want=$(awk -v k="$REL/$ARCH/bsd.rd" '$2 == k { print $1 }' SHA256.lock)
have=$(sha256 -q bsd.rd)
[ -n "$want" ] && [ "$want" = "$have" ] ||
	die "bsd.rd: hash $have is not the locked $want"
log "bsd.rd matches the lock: $have"
head -1 $KEY_NAME | grep -q '^untrusted comment: .*public key$' ||
	die "$KEY_NAME does not look like a signify public key"

# The release's bsd.rd is gzip'd (distrib/amd64/ramdisk_cd/Makefile:
# objcopy keeps rd_root_size and rd_root_image, then gzip -9cn).
kind=$(file -b bsd.rd)
echo "bsd.rd: $kind" >$OUT/format.txt
case $kind in
*gzip*)	compressed=gzip
	gzip -dc bsd.rd >$W/bsd ;;
*ELF*)	compressed=no
	cp bsd.rd $W/bsd ;;
*)	die "bsd.rd is neither gzip nor ELF: $kind" ;;
esac
echo "kernel: $(file -b $W/bsd)" >>$OUT/format.txt
log "bsd.rd is compressed: $compressed"

# ---- 2. the ramdisk file system ---------------------------------------------
size=$(rdsetroot -s $W/bsd)
rdsetroot -x $W/bsd $W/ramdisk.fs
[ "$(stat -f %z $W/ramdisk.fs)" = "$size" ] ||
	die "the extracted image is not $size bytes"
echo "reserved space (rdsetroot -s): $size bytes" >>$OUT/format.txt
vnd=$(vnconfig -v $W/ramdisk.fs)
case $vnd in vnd[0-9]*) ;; *) die "vnconfig said: $vnd" ;; esac
disklabel $vnd >$OUT/ramdisk-disklabel.txt 2>&1 || true
# fsck's findings on the image as OpenBSD made it, to compare with ours.
fsck_ffs -n -f /dev/r${vnd}a >$OUT/ramdisk-fsck-before.txt 2>&1 || true
mount /dev/${vnd}a $MNT
{ echo "# before"; df -k $MNT; df -i $MNT; } >$OUT/ramdisk-df.txt
(cd $MNT/etc/signify && ls -l) >$OUT/signify-before.txt
log "ramdisk mounted from $vnd; /etc/signify before:"
cat $OUT/signify-before.txt

# Files in the ramdisk that name one of OpenBSD's keys, before and after
# (for the record; install.sub is the one file changed below). Regular files
# only: the ramdisk's /dev holds device nodes that name this guest's devices.
key_refs() {
	echo "# $1"
	(cd $MNT && find . -type f -exec grep -lE 'openbsd-([0-9]+|\$)[^ ]*\.pub' {} +) || true
}
key_refs before >$OUT/key-references.txt

# ---- 3. the keys: OpenBSD's out, ours in -------------------------------------
# Removed first, so that the space they free is there for ours.
: >$OUT/removed-keys.txt
for k in $MNT/etc/signify/openbsd-*.pub; do
	[ -e "$k" ] || continue
	echo "${k#$MNT} $(sha256 -q "$k") $(sed -n 2p "$k")" >>$OUT/removed-keys.txt
	rm -f "$k"
done
install -o root -g wheel -m 0644 $KEY_NAME $MNT$KEY
cmp -s $KEY_NAME $MNT$KEY || die "our key did not land intact"

# ---- 4. install.sub: our key, and no unverified set -------------------------
# Four lines, each matched as a whole line with its leading tabs, so that a
# changed install.sub fails here instead of being half edited.
# PUB_KEY, two assignments:
#  - the default, used for every install and upgrade;
#  - the bsd.rd-only upgrade (UPGRADE_BSDRD), which reads the NEXT release's
#    key from the installed system (/mnt/etc/signify). The alpha has one key
#    and no next one, and a key read from the disk being upgraded is only as
#    good as that disk. So it, too, uses our key from the ramdisk.
# The two questions that let a person or a response file install a set that
# did not verify (decision AI): a set whose checksum is wrong, and a list
# that is missing or whose signature fails. Each `if` now always takes its
# abort branch, which is left as it was (clean up; `$AI && exit 1`; return).
# "Fetching of ... failed. Continue anyway?" stays: going on there drops the
# set, so nothing unverified is installed.
cp $MNT/install.sub $W/install.sub.orig
awk -v key="$KEY" -v refuse="PukaraBSD installs no unverified set." '
$0 == "PUB_KEY=/etc/signify/openbsd-${VERSION}-base.pub" {
	print "PUB_KEY=" key; n++; next }
$0 == "\t\t\tPUB_KEY=/mnt/etc/signify/openbsd-$((VERSION + 1))-base.pub" {
	print "\t\t\tPUB_KEY=" key; n++; next }
$0 == "\t\t\t\tif ! ask_yn \"Checksum test for $_f failed. Continue anyway?\"; then" {
	print "\t\t\t\tif echo \"Checksum test for $_f failed. " refuse "\"; then"; n++; next }
$0 == "\t\t! ask_yn \"$_issue. Continue without verification?\"; then" {
	print "\t\techo \"$_issue. " refuse "\"; then"; n++; next }
{ print }
END { if (n != 4) { print "matched " n " of 4 lines" > "/dev/stderr"; exit 1 } }
' $W/install.sub.orig >$W/install.sub.new || die "install.sub is not as expected"
grep -n 'openbsd-.*\.pub' $W/install.sub.new && die "install.sub still names an OpenBSD key"
grep -n -e 'Continue without verification' -e 'Checksum test .* Continue anyway' \
    $W/install.sub.new && die "install.sub still offers to install an unverified set"
# Written in place: the file keeps its inode, mode and the links to it.
cat $W/install.sub.new >$MNT/install.sub
cmp -s $W/install.sub.new $MNT/install.sub || die "install.sub did not land intact"
diff -u $W/install.sub.orig $MNT/install.sub >$OUT/install.sub.diff || true
[ "$(grep -c '^[-+][^-+]' $OUT/install.sub.diff)" = 8 ] ||
	die "install.sub.diff does not change exactly four lines"
grep -n PUB_KEY $MNT/install.sub >$OUT/install.sub.pub_key.txt
grep -n 'installs no unverified set' $MNT/install.sub >>$OUT/install.sub.pub_key.txt

(cd $MNT/etc/signify && ls -l) >$OUT/signify-after.txt
key_refs after >>$OUT/key-references.txt
{ echo "# after"; df -k $MNT; df -i $MNT; } >>$OUT/ramdisk-df.txt
log "/etc/signify after:"
cat $OUT/signify-after.txt
cat $OUT/install.sub.diff

# ---- 5. back into the kernel ------------------------------------------------
umount $MNT
fsck_ffs -n -f /dev/r${vnd}a >$OUT/ramdisk-fsck-after.txt 2>&1 ||
	die "the changed ramdisk file system does not check clean"
# fsck -n exits 0 even when it finds something. What it finds must be what
# it found in OpenBSD's own image.
findings() { grep -v -e '^\*\* ' -e ' files, .* used, ' "$1" || true; }
[ "$(findings $OUT/ramdisk-fsck-before.txt)" = "$(findings $OUT/ramdisk-fsck-after.txt)" ] ||
	die "fsck finds something in the changed ramdisk that it did not find before"
vnconfig -u $vnd
vnd=
rdsetroot $W/bsd $W/ramdisk.fs
rdsetroot -x $W/bsd $W/check.fs
cmp -s $W/ramdisk.fs $W/check.fs || die "the kernel does not hold the changed image"

case $compressed in
gzip)	gzip -9cn $W/bsd >$OUT/bsd.rd ;;
no)	cp $W/bsd $OUT/bsd.rd ;;
esac
file -b $OUT/bsd.rd >>$OUT/format.txt
{
	echo "in   $have  bsd.rd ($REL/$ARCH, OpenBSD)"
	echo "out  $(sha256 -q $OUT/bsd.rd)  bsd.rd (PukaraBSD, trusts $KEY_NAME only)"
	echo "out  $(sha256 -q $W/bsd)  bsd.rd uncompressed"
} >$OUT/SHA256.txt
cat $OUT/SHA256.txt
log "done"
