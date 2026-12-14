#!/bin/sh
# Runs as root inside the builder guest (builder.py job). Makes the PukaraBSD
# install kernel: our own RAMDISK_CD kernel (build-kernel.sh --config
# RAMDISK_CD: patches 0004 and 0007, decisions FI, FK, FX) holding the
# ramdisk file system of OpenBSD's bsd.rd, changed so that it trusts only
# our release key and installs no set that did not verify (stages A3 and
# A8, decision AI). The programs in the ramdisk stay OpenBSD's binaries.
#
# The file system is not changed in place: a mounted file system takes the
# time of the build into every file touched and into its own records, and
# no two builds would give the same bsd.rd. The changed tree is made into a
# new image the way OpenBSD's distrib/amd64/ramdisk_cd/Makefile makes its
# own (makefs, the disk type of the label, minfree=0, density=4096), with
# one fixed date for everything in it (makefs -T) and the label's ID of
# OpenBSD's image in place of the random one makefs writes.
#
# Handed over beside this script:
#   job.conf      REL, RELN, ARCH, KEY_NAME (the public key's file name),
#                 KERNEL_SHA256 (the hash the kernel job wrote),
#                 PUKARA_SOURCE_DATE_EPOCH (alpha.conf)
#   bsd.rd        OpenBSD's install kernel, as downloaded
#   SHA256.lock   its expected hash
#   kernel.bsd    our RAMDISK_CD kernel, as the kernel job linked it
#   $KEY_NAME     our public release key (in the alpha the TEST key)
#   install-layout.sub  the function that prints the disk layout (GZ)
#
# Brings back in /job/out: bsd.rd, install.sub.diff, signify-before.txt,
# signify-after.txt, removed-keys.txt, ramdisk-tree.txt (every file of the
# new image) and a few records of what was found.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf

OUT=/job/out
W=/tmp/ramdisk
MNT=/tmp/ramdisk-mnt
MNT2=/tmp/ramdisk-mnt2
KEY=/etc/signify/$KEY_NAME

log() { echo "== $(date -u +%H:%M:%S) $*"; }
die() { echo "ramdisk: $*"; exit 1; }

vnd=
vnd2=
cleanup() {
	umount $MNT 2>/dev/null || true
	umount $MNT2 2>/dev/null || true
	[ -n "$vnd" ] && vnconfig -u $vnd 2>/dev/null || true
	[ -n "$vnd2" ] && vnconfig -u $vnd2 2>/dev/null || true
}
trap cleanup EXIT

rm -rf $W $MNT $MNT2
mkdir -p $W $MNT $MNT2
case ${PUKARA_SOURCE_DATE_EPOCH:-} in
''|*[!0-9]*) die "job.conf gives no PUKARA_SOURCE_DATE_EPOCH" ;;
esac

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

# ---- 4. install.sub: our key, no unverified set, no upgrade, our layout ------
# Nine lines, each matched as a whole line with its leading tabs, so that a
# changed install.sub fails here instead of being half edited: seven are
# changed, and two say where lines are put in.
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
# Decision GY: the installer does not upgrade. Every way to an upgrade (the
# menu, "upgrade -af", an unattended or automatic upgrade) ends at one line
# of the script's last case, which now refuses. An upgrade by OpenBSD's
# installer deletes parts of the installed system before it finds that the
# kernels are immutable, and one that gets through leaves a system that
# does not boot (docs/plans/README.md, "The installer's upgrade").
# Decision GZ: the layout offered for the root disk is ours
# (install-layout.sub, put in before disklabel_autolayout), in the two
# lines that show and write the automatic layout; a line before them makes
# it. When it cannot be made, or the disk does not take it, an unattended
# install stops there (it would ask the same questions for ever), and a
# person is asked again. Whoever answers (C)ustom, or names a template in a response file, lays
# the disk out themselves: the gate check-mounts.sh then says what is missing.
cp $MNT/install.sub $W/install.sub.orig
[ -s install-layout.sub ] || die "no install-layout.sub beside the job"
LAYOUT=/tmp/i/pukara.layout
awk -v key="$KEY" -v refuse="PukaraBSD installs no unverified set." \
    -v block=install-layout.sub -v layout="$LAYOUT" \
    -v noupgrade="PukaraBSD does not upgrade an installed system from this medium." \
    -v nolayout="PukaraBSD: the size of the memory was not found, so there is no disk layout." \
    -v toosmall="PukaraBSD: the disk took no layout; it may be too small." '
$0 == "PUB_KEY=/etc/signify/openbsd-${VERSION}-base.pub" {
	print "PUB_KEY=" key; n++; next }
$0 == "\t\t\tPUB_KEY=/mnt/etc/signify/openbsd-$((VERSION + 1))-base.pub" {
	print "\t\t\tPUB_KEY=" key; n++; next }
$0 == "\t\t\t\tif ! ask_yn \"Checksum test for $_f failed. Continue anyway?\"; then" {
	print "\t\t\t\tif echo \"Checksum test for $_f failed. " refuse "\"; then"; n++; next }
$0 == "\t\t! ask_yn \"$_issue. Continue without verification?\"; then" {
	print "\t\techo \"$_issue. " refuse "\"; then"; n++; next }
$0 == "upgrade)\tdo_upgrade;;" {
	print "upgrade)\techo \"" noupgrade "\"; exit 1;;"; n++; next }
$0 == "disklabel_autolayout() {" {
	while ((getline line < block) > 0) print line
	print; n++; next }
$0 == "\t_qst=\"Use (A)uto layout, (E)dit auto layout, or create (C)ustom layout?\"" {
	print "\tpukara_layout >" layout " || err_exit \"" nolayout "\""; print; n++; next }
$0 == "\t\tdisklabel -h -A $_disk | egrep \"^#  |^  [${PARTITIONS}]:\"" {
	print "\t\tdisklabel -h -A -T " layout " $_disk | egrep \"^#  |^  [${PARTITIONS}]:\""; n++; next }
$0 == "\t\tdisklabel -F $_f $_op -A $_disk" {
	print "\t\tdisklabel -F $_f $_op -A -T " layout " $_disk || { $AI && err_exit \"" toosmall "\"; return 1; }"; n++; next }
{ print }
END { if (n != 9) { print "matched " n " of 9 lines" > "/dev/stderr"; exit 1 } }
' $W/install.sub.orig >$W/install.sub.new || die "install.sub is not as expected"
grep -n 'do_upgrade;;' $W/install.sub.new && die "install.sub still starts an upgrade"
[ "$(grep -c -e "-A -T $LAYOUT " $W/install.sub.new)" = 2 ] || die "install.sub does not use our layout twice"
# One line is left that lays a disk out another way: the template a response
# file may name ("URL to autopartitioning template"), which is its writer's.
[ "$(grep -c 'disklabel .*-A \$_disk' $W/install.sub.new)" = 1 ] ||
    die "install.sub still writes or shows OpenBSD's automatic layout for a disk"
grep -n 'openbsd-.*\.pub' $W/install.sub.new && die "install.sub still names an OpenBSD key"
grep -n -e 'Continue without verification' -e 'Checksum test .* Continue anyway' \
    $W/install.sub.new && die "install.sub still offers to install an unverified set"
# Written in place: the file keeps its inode, mode and the links to it.
cat $W/install.sub.new >$MNT/install.sub
cmp -s $W/install.sub.new $MNT/install.sub || die "install.sub did not land intact"
diff -u $W/install.sub.orig $MNT/install.sub >$OUT/install.sub.diff || true
# Seven lines changed (a line out and a line in each), and the lines put in:
# the layout function and the one line that calls it.
put_in=$(( $(wc -l <install-layout.sub) + 1 ))
[ "$(grep -c '^-[^-]' $OUT/install.sub.diff)" = 7 ] &&
    [ "$(grep -c -E '^\+([^+]|$)' $OUT/install.sub.diff)" = $((7 + put_in)) ] ||
	die "install.sub.diff does not change exactly seven lines and add $put_in"
grep -n PUB_KEY $MNT/install.sub >$OUT/install.sub.pub_key.txt
grep -n 'installs no unverified set' $MNT/install.sub >>$OUT/install.sub.pub_key.txt
grep -n -e 'does not upgrade' -e 'pukara' $MNT/install.sub >$OUT/install.sub.gy-gz.txt

(cd $MNT/etc/signify && ls -l) >$OUT/signify-after.txt
key_refs after >>$OUT/key-references.txt
{ echo "# after"; df -k $MNT; df -i $MNT; } >>$OUT/ramdisk-df.txt
log "/etc/signify after:"
cat $OUT/signify-after.txt
cat $OUT/install.sub.diff

# ---- 5. the file system, made again ------------------------------------------
# What must be the same in the new image, for every file of a tree: kind,
# owner, group, mode, number of links, flags, a link's target, a file's
# hash, a device's numbers, and which names are links to one file. Not in
# the record: the times (they are what changes), the size a directory
# takes, holes in a file, and the order of a directory's entries. makefs
# writes the entries in the order the mounted tree gives them; that order
# comes from OpenBSD's image and from the same changes made the same way,
# so it is the same in every build, but nothing here makes it so.
# Each part is written to a file first: a pipe would hide a failure of
# mtree or of find, and two records cut short alike would compare equal.
tree_record() {
	(cd $1 && mtree -c -n -k type,uid,gid,mode,nlink,link,sha256digest,flags -p .) >$W/record.mtree ||
		{ echo "ramdisk: mtree failed on $1" >&2; exit 1; }
	(cd $1 && find . \( -type c -o -type b \) -exec stat -f '%N %Sp %u %g %Hr %Lr' {} +) >$W/record.dev ||
		{ echo "ramdisk: listing the devices of $1 failed" >&2; exit 1; }
	(cd $1 && find . ! -type d -links +1 -exec stat -f '%i %N' {} +) >$W/record.links ||
		{ echo "ramdisk: listing the links of $1 failed" >&2; exit 1; }
	grep -v '^#' $W/record.mtree
	sort $W/record.dev
	# One line per file with more than one name: its names, without the
	# inode number, which is another in the new image.
	sort $W/record.links |
	    awk '{ if ($1 != last) { if (line != "") print line; line = "links:"; last = $1 } line = line " " $2 }
		END { if (line != "") print line }' | sort
}
umount $MNT
mount -r /dev/${vnd}a $MNT
tree_record $MNT >$W/tree-edited.txt
[ "$(grep -c 'sha256digest=' $W/tree-edited.txt)" -gt 20 ] ||
	die "the record of the changed tree names too few files to be one"
[ "$(grep -c '^\./dev/' $W/tree-edited.txt)" -gt 20 ] ||
	die "the record of the changed tree names too few devices to be one"
# The install programs are one file with many names.
[ "$(grep '^links: ' $W/tree-edited.txt | awk '{ if (NF - 1 > n) n = NF - 1 } END { print n + 0 }')" -gt 20 ] ||
	die "the record of the changed tree has no file with many names"

# The disk type and the label's ID of OpenBSD's image.
dtype=$(awk '$1 == "disk:" { print $2 }' $OUT/ramdisk-disklabel.txt)
duid=$(awk '$1 == "duid:" { print $2 }' $OUT/ramdisk-disklabel.txt)
case $dtype in rdroot*) ;; *) die "the label of OpenBSD's image has disk type '$dtype'" ;; esac
case $duid in
[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
*) die "the label of OpenBSD's image has the ID '$duid'" ;;
esac
grep -q "^$dtype|" /etc/disktab || die "/etc/disktab has no disk type $dtype"

makefs -T "$PUKARA_SOURCE_DATE_EPOCH" -o disklabel=$dtype,minfree=0,density=4096 \
    $W/new.fs $MNT >$OUT/makefs.txt 2>&1 || { cat $OUT/makefs.txt; die "makefs failed"; }
umount $MNT
vnconfig -u $vnd
vnd=
[ "$(stat -f %z $W/new.fs)" = "$size" ] ||
	die "the new image is $(stat -f %z $W/new.fs) bytes, not the $size the kernel reserves"

# The label: makefs fills its ID with random bytes. OpenBSD's ID goes in
# their place, and the label's checksum is made again. The label is read
# as <sys/disklabel.h> lays it out; if that reading were wrong, the
# checksum of the label as makefs wrote it would not come out as zero, and
# this stops.
perl -e '
	my ($file, $duid) = @ARGV;
	open(my $f, "+<", $file) or die "$file: $!\n";
	binmode $f;
	sysseek($f, 512, 0) == 512 or die "seek: $!\n";
	sysread($f, my $l, 404) == 404 or die "the label is short\n";
	unpack("V", substr($l, 0, 4)) == 0x82564557 && unpack("V", substr($l, 132, 4)) == 0x82564557
	    or die "no disklabel in sector 1\n";
	my $end = 148 + 16 * unpack("v", substr($l, 138, 2));
	$end <= 404 or die "the label has too many partitions\n";
	my $sum = sub { my $x = 0; $x ^= $_ for unpack("v*", substr($l, 0, $end)); $x };
	$sum->() == 0 or die "the checksum of the label as makefs wrote it is not right\n";
	substr($l, 64, 8) = pack("H16", $duid);
	substr($l, 136, 2) = pack("v", 0);
	substr($l, 136, 2) = pack("v", $sum->());
	$sum->() == 0 or die "the new checksum is not right\n";
	sysseek($f, 512, 0) == 512 or die "seek: $!\n";
	syswrite($f, $l) == 404 or die "write: $!\n";
	close($f) or die "close: $!\n";
' $W/new.fs "$duid" || die "the label of the new image could not be given its ID"

# The checks run on a copy, so that the image that goes into the kernel is
# the one made above and nothing has mounted it.
cp $W/new.fs $W/verify.fs
vnd2=$(vnconfig -v $W/verify.fs)
case $vnd2 in vnd[0-9]*) ;; *) die "vnconfig said: $vnd2" ;; esac
disklabel $vnd2 >$OUT/ramdisk-disklabel-after.txt 2>&1 || true
# The kernel reads the label only if its checksum is right; a label it
# does not accept would come back without this ID.
[ "$(awk '$1 == "duid:" { print $2 }' $OUT/ramdisk-disklabel-after.txt)" = "$duid" ] ||
	die "the kernel does not read the ID $duid from the new image's label"
# The two labels must say the same but for the line that names the device.
[ "$(grep -v '^# /dev/' $OUT/ramdisk-disklabel.txt)" = "$(grep -v '^# /dev/' $OUT/ramdisk-disklabel-after.txt)" ] ||
	die "the label of the new image is not the label of OpenBSD's image"
fsck_ffs -n -f /dev/r${vnd2}a >$OUT/ramdisk-fsck-after.txt 2>&1 ||
	die "the new ramdisk file system does not check clean"
# fsck -n exits 0 even when it finds something. What it finds must be what
# it found in OpenBSD's own image.
findings() { grep -v -e '^\*\* ' -e ' files, .* used, ' "$1" || true; }
[ "$(findings $OUT/ramdisk-fsck-before.txt)" = "$(findings $OUT/ramdisk-fsck-after.txt)" ] ||
	die "fsck finds something in the new ramdisk that it did not find in OpenBSD's"
mount -r /dev/${vnd2}a $MNT2
tree_record $MNT2 >$W/tree-new.txt
{ echo "# the new image"; df -k $MNT2; df -i $MNT2; } >>$OUT/ramdisk-df.txt
# Every file of the new image carries the one date.
dates=$(find $MNT2 -exec stat -f %m {} + | sort -u)
umount $MNT2
vnconfig -u $vnd2
vnd2=
cmp -s $W/tree-edited.txt $W/tree-new.txt || {
	diff $W/tree-edited.txt $W/tree-new.txt | head -20
	die "the new image does not hold the changed tree as it was"
}
[ "$dates" = "$PUKARA_SOURCE_DATE_EPOCH" ] ||
	die "the files of the new image are not all dated $PUKARA_SOURCE_DATE_EPOCH: $(echo $dates | cut -c1-200)"
cp $W/tree-new.txt $OUT/ramdisk-tree.txt
log "the new image holds the changed tree: $(grep -c 'sha256digest=' $W/tree-new.txt) files, $(grep -c '^\./dev/' $W/tree-new.txt) devices, $(grep -c '^links: ' $W/tree-new.txt) files with more than one name, all dated $PUKARA_SOURCE_DATE_EPOCH"
mv $W/new.fs $W/ramdisk.fs
echo "ramdisk image  $(sha256 -q $W/ramdisk.fs)" >$OUT/ramdisk-image.sha256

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
