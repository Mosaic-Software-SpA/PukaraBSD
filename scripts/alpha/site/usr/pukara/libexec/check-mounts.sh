#!/bin/sh
# Gate (decision CN, first half): no file system of the host is mounted
# wxallowed, and /etc/fstab asks for it nowhere. A program marked WXNEEDED
# then gets no memory that is writable and executable at once anywhere on
# the host. install.site takes the option off every line of /etc/fstab.
# Prints one line per check; exits 1 if the option is found, 2 if the
# script could not do its work.
#
# Not checked here: that root cannot add the option again with "mount -u"
# at securelevel 2. The kernel does not refuse that yet (second half of CN).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

fstab=${1:-/etc/fstab}
[ -r "$fstab" ] || { echo "cannot read $fstab"; exit 2; }
status=0

# with_option FILE: print the lines of an fstab whose options (the fourth
# field) name wxallowed.
with_option() {
	awk '$1 !~ /^#/ && NF >= 4 { n = split($4, o, ",")
	    for (i = 1; i <= n; i++) if (o[i] == "wxallowed") { print; break } }' "$1"
}

# The control: the test finds the option in a line that has it, and not in
# one that only looks like it.
sample=$(mktemp /tmp/pkr-mounts.XXXXXXXXXX) || exit 2
trap 'rm -f "$sample"' 0
printf '%s\n' 'abc.a /usr/local ffs rw,wxallowed,nodev 1 2' \
    'abc.b /wxallowed ffs rw,nodev 1 2' '#abc.c /x ffs rw,wxallowed 1 2' >"$sample"
found=$(with_option "$sample")
if [ "$found" = 'abc.a /usr/local ffs rw,wxallowed,nodev 1 2' ]; then
	echo "ok: control: the test finds wxallowed in a sample line that has it, and only there"
else
	echo "WRONG: control: the test does not find wxallowed in a sample fstab ('$found')"
	exit 2
fi

found=$(with_option "$fstab")
if [ -z "$found" ]; then
	echo "ok: no line of $fstab asks for wxallowed ($(grep -c '^[^#]' "$fstab") lines)"
else
	echo "WRONG: $fstab asks for wxallowed:"
	echo "$found"
	status=1
fi

mounted=$(mount) || { echo "mount failed"; exit 2; }
count=$(echo "$mounted" | grep -c .)
found=$(echo "$mounted" | grep -w wxallowed)
if [ "$count" -lt 1 ]; then
	echo "WRONG: mount lists no file system"
	status=1
elif [ -z "$found" ]; then
	echo "ok: none of the $count mounted file systems is wxallowed"
else
	echo "WRONG: mounted wxallowed:"
	echo "$found"
	status=1
fi
exit $status
