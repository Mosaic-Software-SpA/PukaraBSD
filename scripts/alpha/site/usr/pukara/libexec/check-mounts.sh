#!/bin/sh
# Gate (decisions CN, FQ, GC, GK and GZ): no file system of the host is mounted
# wxallowed, /etc/fstab asks for it nowhere, and at securelevel 2 root can
# neither add it to a mounted file system nor mount a new one with it. A
# program marked WXNEEDED then gets no memory that is writable and
# executable at once anywhere on the host. Nor can root, at securelevel 2,
# take noexec, nosuid, nodev or rdonly off a mounted file system (FQ), nor
# get the same by another way (GC): unmount a file system that was mounted
# before the securelevel rose, or mount a new one without noexec, nosuid
# and nodev. And a new file system goes on a directory directly in /mnt,
# nowhere else (GK): over /etc or /usr/local it would put its own files
# where the system reads immutable ones.
# And the kernel's record of refusals is on a file system of its own (GZ).
# install.site takes wxallowed off every line of /etc/fstab; the kernel
# refuses the rest (patch 0102). Run as root on a booted system.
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
# mark: note where the kernel's log ends. logged PATTERN: a line that fits
# is among those written since, and is printed; one from before does not
# count.
mark() { lmark=$(dmesg | wc -l); }
logged() {
	line=$(dmesg | sed -n "$((lmark + 1)),\$p" | grep "$1" | tail -n 1)
	if [ -n "$line" ]; then
		echo "ok: the kernel logged the refusal: $line"
	else
		echo "WRONG: the kernel's log has no new line with '$1'"
		status=1
	fi
}
mark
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
logged "^mount: refused wxallowed on $mp by "

# ---- decision FQ ------------------------------------------------------------
# options MP: the options of the file system mounted on MP, as mount prints
# them.
options() { mount | awk -v mp="$1" '$3 == mp' | sed 's/.*(\(.*\))$/\1/'; }
has() { case ", $(options "$1")," in *", $2,"*) return 0 ;; esac; return 1; }

# On a file system of the host: /tmp has all three options (install.site).
# mount(8) takes the options of an update from /etc/fstab and from -o, so
# "-o exec" asks for all of them but noexec.
kctl=/usr/pukara/bin/pukara-kctl
for pair in noexec:exec nosuid:suid nodev:dev; do
	on=${pair%%:*} off=${pair##*:}
	if ! has /tmp $on; then
		echo "WRONG: /tmp is mounted without $on ($(options /tmp)): nothing to try"
		status=1
		continue
	fi
	before=$(options /tmp)
	mark
	out=$(mount -u -o $off /tmp 2>&1)
	st=$?
	after=$(options /tmp)
	case $st:$out in
	*"Operation not permitted"*)
		if [ "$after" = "$before" ]; then
			echo "ok: taking $on off /tmp by remount is refused (EPERM); it stays: $after"
		else
			echo "WRONG: /tmp changed from ($before) to ($after)"
			status=1
		fi
		logged "^mount: refused an update of /tmp without $on by " ;;
	*)	echo "WRONG: mount -u -o $off /tmp: exit $st: $out; now ($after)"
		status=1
		mount -u /tmp >/dev/null 2>&1 ;;
	esac
done
# A file system of memory, mounted read-only and with the three options,
# for the trial of read-only, which no file system of the host is. mount(8)
# cannot update such a file system, so pukara-kctl asks the kernel itself:
# an update with every option the file system has but one. The kernel's
# own line in the log shows that the refusal is this rule's.
work=$(mktemp -d /mnt/pkr-mounts-fs.XXXXXXXXXX) || exit 2
other=$(mktemp -d /tmp/pkr-mounts-fs.XXXXXXXXXX) || exit 2
trap 'umount "$work" 2>/dev/null; rmdir "$work" "$other" 2>/dev/null; rm -f "$sample"' 0
if out=$(mount_mfs -s 4m -o rdonly,noexec,nosuid,nodev swap "$work" 2>&1) &&
    has "$work" read-only && has "$work" noexec && has "$work" nosuid && has "$work" nodev; then
	echo "ok: control: a new file system without wxallowed is mounted at securelevel $level ($(options "$work"))"
	for on in rdonly noexec nosuid nodev; do
		before=$(options "$work")
		mark
		out=$($kctl try-mount-update "$work" $on 2>&1)
		after=$(options "$work")
		if [ "$out" = "update refused: Operation not permitted" ] && [ "$after" = "$before" ]; then
			echo "ok: an update of it without $on, asked of the kernel directly, is refused (EPERM); it stays: $after"
			logged "^mount: refused an update of $work without $on by "
		else
			echo "WRONG: an update of $work without $on: '$out'; before ($before), now ($after)"
			status=1
		fi
	done
else
	echo "WRONG: control: a file system of memory cannot be mounted read-only on $work ($out; $(options "$work")): the trials on it are not made"
	status=1
fi
# Decision GK, while that file system is mounted on a directory in /mnt,
# which is the control: nowhere else, with the same options. Over /etc and
# over /usr/local (a mount point) are the ways a reviewer named; /mnt
# itself and a directory deeper in /mnt are not "directly in /mnt"; and on
# top of the file system just mounted is not either.
mounted_on() { mount | awk -v mp="$1" '$3 == mp' | grep -q .; }
count_on() { mount | awk -v mp="$1" '$3 == mp' | grep -c .; }
mkdir -p /mnt/pkr-mounts-deep.$$/in
for place in "$other" /etc /usr/local /mnt /mnt/pkr-mounts-deep.$$/in "$work"; do
	n0=$(count_on "$place")
	mark
	out=$(mount_mfs -s 4m -o rdonly,noexec,nosuid,nodev swap "$place" 2>&1)
	st=$?
	if [ "$(count_on "$place")" != "$n0" ]; then
		echo "WRONG: a new file system was mounted on $place at securelevel $level"
		status=1
		umount "$place" 2>/dev/null
	else
		case $out in
		*"Operation not permitted"*)
			echo "ok: a new mount on $place, with the three options, is refused (EPERM)"
			logged "^mount: refused a new mount on $place by .*: not a directory directly in /mnt" ;;
		*)	echo "WRONG: the new mount on $place failed, but not with EPERM: exit $st: $out"
			status=1 ;;
		esac
	fi
done
rmdir /mnt/pkr-mounts-deep.$$/in /mnt/pkr-mounts-deep.$$ 2>/dev/null
# "/mnt" is the system's, whatever root directory the process has (found by
# two reviews: a process in a chroot named another directory by it).
# pukara-kctl asks the kernel itself, with arguments no file system
# accepts, so nothing is ever mounted, and the error tells where the
# request stopped: EPERM at the kernel's rule; another error after it, in
# the file system's own code. Two controls: the same request for a
# directory in the real /mnt, without a chroot and from a process whose
# root directory is / by chroot.
mkdir -p "$other/mnt/x" /mnt/pkr-mounts-place.$$
for root in "" /; do
	out=$($kctl try-mount-new /mnt/pkr-mounts-place.$$ $root 2>&1)
	case $out in
	"new mount refused: Operation not permitted" | mounted | "")
		echo "WRONG: control: a new mount asked of the kernel for a directory in /mnt${root:+, after chroot $root}: '$out': the next check shows nothing"
		status=1 ;;
	"new mount refused: "*)
		echo "ok: control: asked of the kernel directly${root:+ after chroot $root}, a new mount on a directory in /mnt passes the rule of the place (then: ${out#new mount refused: })" ;;
	*)	echo "WRONG: control: $out"
		status=1 ;;
	esac
done
mark
out=$($kctl try-mount-new /mnt/x "$other" 2>&1)
if [ "$out" = "new mount refused: Operation not permitted" ]; then
	echo "ok: the same from a process with $other as its root directory, for /mnt/x there, is refused (EPERM)"
	logged "^mount: refused a new mount on /mnt/x by .*: not a directory directly in /mnt"
else
	echo "WRONG: a new mount from a process with a root directory of its own: '$out'"
	status=1
fi
rmdir "$other/mnt/x" "$other/mnt" /mnt/pkr-mounts-place.$$ 2>/dev/null
# Decision GC. What was mounted at securelevel 2 can be unmounted: the
# control of the refusals below.
if mounted_on "$work"; then
	if out=$(umount "$work" 2>&1) && ! mounted_on "$work"; then
		echo "ok: control: the file system mounted at securelevel $level is unmounted again"
	else
		echo "WRONG: control: the file system mounted at securelevel $level cannot be unmounted: $out"
		status=1
	fi
fi
# A file system of the host, mounted before the securelevel rose, is not
# unmounted, forced or not. The refusal comes before the kernel looks
# whether the file system is in use, so EPERM is this rule's.
sysfs=$mp
mounted_on /home && sysfs=/home
for how in "" -f; do
	before=$(options "$sysfs")
	mark
	out=$(umount $how "$sysfs" 2>&1)
	st=$?
	if mounted_on "$sysfs"; then
		case $out in
		*"Operation not permitted"*)
			echo "ok: umount${how:+ $how} $sysfs is refused (EPERM); it stays mounted: $(options "$sysfs")"
			logged "^unmount: refused for $sysfs by " ;;
		*)	echo "WRONG: umount${how:+ $how} $sysfs failed, but not with EPERM: exit $st: $out"
			status=1 ;;
		esac
	else
		echo "WRONG: umount${how:+ $how} $sysfs unmounted a file system of the host at securelevel $level (it had: $before)"
		status=1
		mount "$sysfs" >/dev/null 2>&1
	fi
done
# A new mount without one of the three options, each in turn.
for on in noexec nosuid nodev; do
	opts=$(echo rdonly,noexec,nosuid,nodev | sed "s/,$on//")
	mark
	out=$(mount_mfs -s 4m -o "$opts" swap "$work" 2>&1)
	st=$?
	if mounted_on "$work"; then
		echo "WRONG: a new file system was mounted without $on at securelevel $level: $(options "$work")"
		status=1
		umount "$work" 2>/dev/null
	else
		case $out in
		*"Operation not permitted"*)
			echo "ok: a new mount without $on (-o $opts) is refused (EPERM)"
			logged "^mount: refused a new mount on $work without $on by " ;;
		*)	echo "WRONG: the new mount without $on failed, but not with EPERM: exit $st: $out"
			status=1 ;;
		esac
	fi
done
# A new mount with wxallowed. It names the three options, so that only the
# rule for wxallowed can be what refuses it.
mark
out=$(mount_mfs -s 4m -o wxallowed,noexec,nodev,nosuid swap "$work" 2>&1)
st=$?
if mount | awk -v mp="$work" '$3 == mp' | grep -q .; then
	echo "WRONG: a new file system was mounted with -o wxallowed at securelevel $level: $(options "$work")"
	status=1
else
	case $out in
	*"Operation not permitted"*)
		echo "ok: a new mount with wxallowed is refused (EPERM)"
		logged "^mount: refused a new mount with wxallowed on $work by " ;;
	*)	echo "WRONG: the new mount with wxallowed failed, but not with EPERM: exit $st: $out"
		status=1 ;;
	esac
fi

# ---- decision GZ ------------------------------------------------------------
# The kernel's record of refusals has a file system of its own: /var/log is
# a mount point, with nodev, nosuid and noexec, and /var/log/kernel is on it
# and not on the file system of /var. What a user can make the kernel write
# (10 lines a second at most) then fills that file system and not /var.
# device FILE: the device of the file system FILE is on, as df prints it.
device() { df -P "$1" 2>/dev/null | awk 'NR == 2 { print $1 }'; }
# The control: the test tells two file systems apart, and one from itself.
if [ -n "$(device /tmp)" ] && [ "$(device /tmp)" != "$(device /)" ] &&
    [ "$(device /etc)" = "$(device /)" ]; then
	echo "ok: control: the test tells /tmp from / by the device, and finds /etc on the device of /"
else
	echo "WRONG: control: the test cannot tell file systems apart (/ $(device /), /tmp $(device /tmp), /etc $(device /etc))"
	exit 2
fi
if mounted_on /var/log; then
	echo "ok: /var/log is a file system of its own ($(device /var/log): $(options /var/log))"
	for on in nodev nosuid noexec; do
		if has /var/log $on; then
			echo "ok: /var/log is mounted $on"
		else
			echo "WRONG: /var/log is mounted without $on ($(options /var/log))"
			status=1
		fi
	done
else
	echo "WRONG: /var/log is not a file system of its own: the record of refusals shares $(device /var/log) with $(df -P /var/log | awk 'NR == 2 { print $6 }')"
	status=1
fi
record=/var/log/kernel
if [ -f $record ] && [ "$(device $record)" = "$(device /var/log)" ] &&
    [ "$(device $record)" != "$(device /var)" ]; then
	echo "ok: $record is on the file system of /var/log, not on that of /var ($(device /var))"
else
	echo "WRONG: $record is missing, or not on a file system apart from /var ($(device $record); /var is $(device /var))"
	status=1
fi
exit $status
