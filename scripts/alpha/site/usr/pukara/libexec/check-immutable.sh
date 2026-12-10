#!/bin/sh
# Gate: every file on the load-time verification list
# (/etc/pukara/vexec.manifest, lines "SHA256 (PATH) = HEX") exists and is
# immutable (chflags schg), because the kernel runs or maps as code only a
# listed file that cannot be changed; and so does every file of
# /etc/pukara/boot.files, the files that decide at boot whether and which
# list is loaded. install.site sets the flag.
# Prints the count checked and each file that fails. Exits 0 if all pass,
# 1 if any fails, 2 if the script could not do its work.
#
# stat's %f is the file's flags as a decimal number (8.0's stat has no text
# form of it). schg is SF_IMMUTABLE, 0x20000 = 131072 (sys/sys/stat.h); the
# user flag uchg (0x2) is not enough, its owner can clear it at any
# securelevel.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

manifest=${1:-/etc/pukara/vexec.manifest}
# The files that decide at boot whether and which list is loaded
# (install.site flags them too); one absolute path per line.
bootfiles=${2:-/etc/pukara/boot.files}
[ -r "$manifest" ] || { echo "cannot read the verification list $manifest"; exit 2; }
[ -r "$bootfiles" ] || { echo "cannot read the list of boot files $bootfiles"; exit 2; }
tmp=$(mktemp -d /tmp/pkr-immut.XXXXXXXXXX) || exit 2
trap 'rm -rf "$tmp"' 0
trap 'exit 2' 1 2 15

sed -n 's/^SHA256 (\(.*\)) = [0-9a-f]\{64\}$/\1/p' "$manifest" >$tmp/paths
listed=$(wc -l <$tmp/paths | tr -d ' ')
if [ "$listed" = 0 ]; then
	echo "the verification list $manifest names no files"
	exit 1
fi
sed -n 's/^\(\/[^ ]*\)$/\1/p' "$bootfiles" >>$tmp/paths
count=$(wc -l <$tmp/paths | tr -d ' ')
boot=$((count - listed))
if [ "$boot" = 0 ]; then
	echo "$bootfiles names no files"
	exit 1
fi

# stat does not follow symbolic links here: a listed file that has become a
# link has no flag and fails. Missing files are reported by stat on stderr.
tr '\n' '\0' <$tmp/paths | xargs -0 stat -f '%f %N' >$tmp/flags 2>$tmp/missing
status=0
sed -n 's/^stat: \(.*\): .*$/missing: \1/p' $tmp/missing >$tmp/bad
awk '{ f = $1; sub(/^[^ ]* /, ""); if (int(f / 131072) % 2 != 1) print "not immutable: " $0 }' \
    $tmp/flags >>$tmp/bad
seen=$(wc -l <$tmp/flags | tr -d ' ')
if [ -s $tmp/bad ]; then
	echo "files on the verification list or boot files that fail ($listed listed, $boot boot files):"
	cat $tmp/bad
	status=1
elif [ "$seen" != "$count" ]; then
	echo "checked $seen of $count files; the rest could not be examined"
	status=1
else
	echo "immutable files: $listed on the verification list and $boot boot files"
fi
exit $status
