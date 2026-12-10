#!/bin/sh
# Gate (decision CN): no file system of the host is mounted wxallowed,
# /etc/fstab asks for it nowhere, and root cannot add it to a mounted file
# system at securelevel 2. A program marked WXNEEDED then gets no memory
# that is writable and executable at once anywhere on the host.
# install.site takes the option off every line of /etc/fstab; the kernel
# refuses the remount (patch 0102). Run as root on a booted system.
# Prints one line per check; exits 1 if a check fails, 2 if the script
# could not do its work.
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

# The remount. On the file system that holds /usr/local (where OpenBSD puts
# the option), "mount -u -o wxallowed" must fail with EPERM, the file system
# must stay without the option, and the kernel must log the refusal. The
# control: an update of the same file system that adds nothing is allowed,
# so what is refused is the option, not the update.
level=$(sysctl -n kern.securelevel)
mp=$(df -P /usr/local 2>/dev/null | awk 'NR == 2 { print $6 }')
if [ "$(id -u)" != 0 ] || [ -z "$mp" ]; then
	echo "cannot test the remount: not root, or no file system found for /usr/local"
	exit 2
fi
if [ "$level" -lt 2 ] 2>/dev/null; then
	echo "WRONG: the securelevel is $level: the remount is refused only at 2 or more"
	exit 1
fi
if out=$(mount -u "$mp" 2>&1); then
	echo "ok: control: an update of $mp that adds no option is allowed"
else
	echo "WRONG: control: a plain update of $mp fails ($out), so a refusal below shows nothing"
	status=1
fi
out=$(mount -u -o wxallowed "$mp" 2>&1)
st=$?
now=$(mount | awk -v mp="$mp" '$3 == mp')
case $now in
*wxallowed*)
	echo "WRONG: root added wxallowed to $mp at securelevel $level: $now"
	status=1
	# Take it off again, so that nothing later runs with it.
	mount -u "$mp" >/dev/null 2>&1
	;;
*)
	case $st:$out in
	0:*)	echo "WRONG: mount -u -o wxallowed $mp reports success, yet the option is not there: $now"
		status=1 ;;
	*"Operation not permitted"*)
		echo "ok: adding wxallowed to $mp by remount is refused (EPERM); it stays: $now" ;;
	*)	echo "WRONG: the remount failed, but not with EPERM: exit $st: $out"
		status=1 ;;
	esac
	;;
esac
if dmesg | tail -n 40 | grep -q "^mount: refused wxallowed on $mp by "; then
	echo "ok: the kernel logged the refusal: $(dmesg | grep "^mount: refused wxallowed on $mp by " | tail -n 1)"
else
	echo "WRONG: the kernel's log has no line 'mount: refused wxallowed on $mp by ...'"
	status=1
fi
exit $status
