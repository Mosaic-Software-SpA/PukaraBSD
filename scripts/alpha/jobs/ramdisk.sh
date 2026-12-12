#!/bin/sh
# Runs as root inside the builder guest (builder.py job). Makes the PukaraBSD
# install kernel: our own RAMDISK_CD kernel (build-kernel.sh --config
# RAMDISK_CD: patches 0004 and 0007, decisions FI, FK, FX) holding the
# ramdisk file system of OpenBSD's bsd.rd, changed so that it trusts only
# our release key and installs no set that did not verify (stages A3 and
# A8, decision AI). The programs in the ramdisk stay OpenBSD's binaries.
#
# Handed over beside this script:
#   job.conf      REL, RELN, ARCH, KEY_NAME (the public key's file name),
#                 KERNEL_SHA256 (the hash the kernel job wrote)
#   bsd.rd        OpenBSD's install kernel, as downloaded
#   SHA256.lock   its expected hash
#   kernel.bsd    our RAMDISK_CD kernel, as the kernel job linked it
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
[ "$(sha256 -q kernel.bsd)" = "$KERNEL_SHA256" ] ||
	die "kernel.bsd is not the kernel the kernel job made"
log "kernel.bsd is the kernel job's RAMDISK_CD kernel: $KERNEL_SHA256"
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

# ---- 6. our kernel ------------------------------------------------------------
# Our kernel must reserve exactly the space of OpenBSD's (MINIROOTSIZE of
# RAMDISK_CD), so that the image fits as it is.
ours=$W/ours
cp kernel.bsd $ours
case $(file -b $ours) in *ELF*) ;; *) die "kernel.bsd is not ELF" ;; esac
[ "$(rdsetroot -s $ours)" = "$size" ] ||
	die "our kernel reserves $(rdsetroot -s $ours) bytes, OpenBSD's $size"
strings -a $ours | grep -e '(RAMDISK_CD) #' -e 'PukaraBSD [0-9]' >$OUT/kernel-version.txt || true
grep -q 'PukaraBSD [0-9]' $OUT/kernel-version.txt ||
	die "kernel.bsd holds no PukaraBSD version string"
grep -q '(RAMDISK_CD) #' $OUT/kernel-version.txt ||
	die "kernel.bsd is not a RAMDISK_CD kernel"
log "our kernel:"; cat $OUT/kernel-version.txt

# Decisions FK and FX, again on the kernel that goes into the medium, with
# all its symbols (the release's bsd.rd is stripped below, as OpenBSD's is).
# The control of nm: it finds ether_input.
nm $ours | grep -q ' ether_input$' ||
	die "nm does not find ether_input in our kernel: the symbol check shows nothing"
wlan=$(nm $ours | grep -c ' ieee80211_' || true)
umb=$(nm $ours | grep -c ' umb_' || true)
{
	echo "our kernel, nm: symbols that start with ieee80211_: $wlan"
	echo "our kernel, nm: symbols that start with umb_: $umb"
} >$OUT/wireless.txt
# The control: the same count in OpenBSD's bsd.rd. Its build strips local
# symbols and debug information (objcopy -g -x) but keeps the global ones.
theirs_wlan=$(nm $W/bsd | grep -c ' ieee80211_' || true)
theirs_umb=$(nm $W/bsd | grep -c ' umb_' || true)
{
	echo "OpenBSD's bsd.rd, nm: symbols that start with ieee80211_: $theirs_wlan (control)"
	echo "OpenBSD's bsd.rd, nm: symbols that start with umb_: $theirs_umb (control)"
} >>$OUT/wireless.txt
[ "$theirs_wlan" -gt 0 ] || die "nm finds no net80211 symbol in OpenBSD's bsd.rd either: the check shows nothing"
[ "$wlan" = 0 ] || die "our kernel holds $wlan symbols of net80211 (decision FK)"
[ "$umb" = 0 ] || die "our kernel holds $umb symbols of umb(4) (decision FX)"
# The control that works on a stripped kernel: the driver names of the
# device table (each cfdriver's cd_name is a string of its own). Counted in
# OpenBSD's bsd.rd and in ours by the same method. "an" and "wi" are too
# short for strings(1) and are left out.
drivers="acx ath athn atu atw bwfm bwi iwi iwm iwn iwx malo mtw otus pgt qwx qwz ral rsu rtw rtwn rum run uath upgt ural urtw urtwn wpi zyd umb"
strings -a $W/bsd | sort -u >$W/strings-openbsd
strings -a $ours | sort -u >$W/strings-ours
theirs_n=0 ours_n=0
for d in $drivers; do
	if grep -qx "$d" $W/strings-openbsd; then theirs_n=$((theirs_n + 1)); fi
	if grep -qx "$d" $W/strings-ours; then
		ours_n=$((ours_n + 1)); echo "our kernel names $d"
	fi
done >>$OUT/wireless.txt
{
	echo "driver names, of $(echo $drivers | wc -w | tr -d ' ') wireless drivers and umb, as a string of their own: OpenBSD's bsd.rd $theirs_n, our kernel $ours_n"
	echo "net80211 strings (ieee80211): OpenBSD's bsd.rd $(grep -c ieee80211 $W/strings-openbsd), our kernel $(grep -c ieee80211 $W/strings-ours)"
} >>$OUT/wireless.txt
cat $OUT/wireless.txt
[ "$theirs_n" -gt 0 ] || die "the driver names are not found in OpenBSD's bsd.rd either: the check shows nothing"
[ "$ours_n" = 0 ] || die "our kernel names $ours_n wireless drivers"
log "no wireless driver in our install kernel ($theirs_n of the names in OpenBSD's)"

# ---- 7. the ramdisk into our kernel, as distrib/amd64/ramdisk_cd does ----------
rdsetroot $ours $W/ramdisk.fs
rdsetroot -x $ours $W/check.fs
cmp -s $W/ramdisk.fs $W/check.fs || die "our kernel does not hold the changed image"
objcopy -g -x -R .comment -R .SUNW_ctf -K rd_root_size -K rd_root_image \
    $ours $W/bsd.strip
rdsetroot -x $W/bsd.strip $W/check2.fs
cmp -s $W/ramdisk.fs $W/check2.fs || die "the stripped kernel does not hold the changed image"
[ "$(nm $W/bsd.strip | grep -c -e ' ieee80211_' -e ' umb_' || true)" = 0 ] ||
	die "the stripped kernel holds symbols of net80211 or umb(4)"
echo "our stripped bsd.rd, nm: symbols that start with ieee80211_ or umb_: 0, of $(nm $W/bsd.strip | wc -l | tr -d ' ')" >>$OUT/wireless.txt
gzip -9cn $W/bsd.strip >$OUT/bsd.rd
file -b $OUT/bsd.rd >>$OUT/format.txt
{
	echo "in   $have  bsd.rd ($REL/$ARCH, OpenBSD)"
	echo "in   $KERNEL_SHA256  kernel.bsd (PukaraBSD RAMDISK_CD, unstripped)"
	echo "out  $(sha256 -q $OUT/bsd.rd)  bsd.rd (PukaraBSD kernel, trusts $KEY_NAME only)"
	echo "out  $(sha256 -q $W/bsd.strip)  bsd.rd uncompressed"
} >$OUT/SHA256.txt
cat $OUT/SHA256.txt
log "done"
