#!/bin/sh
# Gate (decisions CN and FQ): no file system of the host is mounted
# wxallowed, /etc/fstab asks for it nowhere, and at securelevel 2 root can
# neither add it to a mounted file system nor mount a new one with it. A
# program marked WXNEEDED then gets no memory that is writable and
# executable at once anywhere on the host. Nor can root, at securelevel 2,
# take noexec, nosuid, nodev or rdonly off a mounted file system.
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

# ---- decision FQ ------------------------------------------------------------
# mark: note where the kernel's log ends. logged TEXT: a line with TEXT is
# among those written since; it is printed.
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
# options MP: the options of the file system mounted on MP, as mount prints
# them.
options() { mount | awk -v mp="$1" '$3 == mp' | sed 's/.*(\(.*\))$/\1/'; }
has() { case ", $(options "$1")," in *", $2,"*) return 0 ;; esac; return 1; }

# A file system of memory for the trials that need one of their own. It is
# mounted with all three options and unmounted at the end.
work=$(mktemp -d /tmp/pkr-mounts-fs.XXXXXXXXXX) || exit 2
trap 'umount "$work" 2>/dev/null; rmdir "$work" 2>/dev/null; rm -f "$sample"' 0
if out=$(mount_mfs -s 4m -o noexec,nosuid,nodev swap "$work" 2>&1) &&
    has "$work" noexec && has "$work" nosuid && has "$work" nodev; then
	echo "ok: control: a new file system without wxallowed is mounted at securelevel $level ($(options "$work"))"
else
	echo "WRONG: control: a file system of memory cannot be mounted on $work ($out; $(options "$work")): the trials below show nothing"
	status=1
fi
# An update that names the options it has is allowed: what is refused
# below is the loss of an option, not the update.
if out=$(mount -u -o noexec,nosuid,nodev "$work" 2>&1); then
	echo "ok: control: an update of it that keeps its options is allowed"
else
	echo "WRONG: control: an update of $work that keeps its options fails ($out)"
	status=1
fi
# Taking one option off. mount(8) takes the options of an update from what
# is mounted and from -o, so "-o exec" asks for all but noexec.
for pair in noexec:exec nosuid:suid nodev:dev; do
	on=${pair%%:*} off=${pair##*:}
	mark
	out=$(mount -u -o $off "$work" 2>&1)
	st=$?
	if ! has "$work" $on; then
		echo "WRONG: root took $on off $work at securelevel $level: $(options "$work")"
		status=1
		continue
	fi
	case $st:$out in
	0:*)	echo "WRONG: mount -u -o $off $work reports success, yet $on is still there"
		status=1 ;;
	*"Operation not permitted"*)
		echo "ok: taking $on off by remount is refused (EPERM); it stays: $(options "$work")"
		logged "^mount: refused an update of $work without $on by " ;;
	*)	echo "WRONG: the remount without $on failed, but not with EPERM: exit $st: $out"
		status=1 ;;
	esac
done
# The same on a file system of the host, for one option it has.
hostfs= hoston= hostoff=
for pair in nosuid:suid nodev:dev noexec:exec; do
	on=${pair%%:*}
	for m in /tmp /var /home /usr; do
		if has $m $on; then hostfs=$m hoston=$on hostoff=${pair##*:}; break 2; fi
	done
done
if [ -z "$hostfs" ]; then
	echo "WRONG: no file system of the host (/tmp, /var, /home, /usr) has nosuid, nodev or noexec: nothing to try"
	status=1
else
	before=$(options $hostfs)
	mark
	out=$(mount -u -o $hostoff $hostfs 2>&1)
	st=$?
	after=$(options $hostfs)
	case $st:$out in
	*"Operation not permitted"*)
		[ "$after" = "$before" ] &&
		    echo "ok: taking $hoston off $hostfs, a file system of the host, is refused (EPERM); it stays: $after" ||
		    { echo "WRONG: $hostfs changed from ($before) to ($after)"; status=1; }
		logged "^mount: refused an update of $hostfs without $hoston by " ;;
	*)	echo "WRONG: mount -u -o $hostoff $hostfs: exit $st: $out; now ($after)"
		status=1
		mount -u $hostfs >/dev/null 2>&1 ;;
	esac
fi
# Read-only to read-write. Making it read-only is allowed; back is not.
if out=$(mount -u -r "$work" 2>&1) && has "$work" read-only; then
	echo "ok: control: the file system is made read-only by an update ($(options "$work"))"
	mark
	out=$(mount -u -w "$work" 2>&1)
	st=$?
	if ! has "$work" read-only; then
		echo "WRONG: root made $work writable again at securelevel $level: $(options "$work")"
		status=1
	else
		case $st:$out in
		*"Operation not permitted"*)
			echo "ok: making it writable again by remount is refused (EPERM); it stays: $(options "$work")"
			logged "^mount: refused an update of $work without rdonly by " ;;
		*)	echo "WRONG: mount -u -w: exit $st: $out"
			status=1 ;;
		esac
	fi
else
	echo "WRONG: control: $work cannot be made read-only ($out; $(options "$work")): the trial of read-write shows nothing"
	status=1
fi
umount "$work" 2>/dev/null
# A new mount with wxallowed.
mark
out=$(mount_mfs -s 4m -o wxallowed,nodev,nosuid swap "$work" 2>&1)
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
exit $status
