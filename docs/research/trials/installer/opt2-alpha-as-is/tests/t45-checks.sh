#!/bin/sh
# Installer trials, tests T4 and T5, on an installed system booted by
# pkrsession.py (run as root, after login, at the system's own securelevel):
# what the installer's and the setup's answers left, and the side effects of
# section 7.4 of the third audit. Prints sections headed "== ". Read-only
# except for a temporary read-only mount of the EFI system partition, and
# what sysupgrade -n writes under /home/_sysupgrade (a throwaway layer).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
sec() { echo; echo "== $*"; }

sec "T4 answers: securelevel and setup records"
echo "kern.securelevel=$(sysctl -n kern.securelevel)"
ls -lo /etc/pukara 2>&1
ls -lo /etc/pukara/setup /etc/pukara/approval 2>&1
for f in /etc/pukara/setup/* /etc/pukara/approval/*; do
	[ -f "$f" ] || continue
	echo "-- $f"; cat "$f"
done
sec "T4 answers: administration over SSH"
rcctl get sshd flags
ps -axo pid,user,comm | awk 'NR == 1 || $3 ~ /sshd/'
sshd -T 2>&1 | egrep -i '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication|authorizedkeysfile|pubkeyacceptedalgorithms|pubkeyauthoptions|authenticationmethods|listenaddress) '
ls -lo /root/.ssh 2>&1
for f in /root/.ssh/authorized_keys /etc/ssh/authorized_keys/*; do
	[ -f "$f" ] && { echo "-- $f"; ssh-keygen -l -f "$f" 2>&1; }
done
sec "T4 answers: listening sockets"
netstat -an -f inet | grep LISTEN
netstat -an -f inet6 | grep LISTEN
sec "T4 answers: the installer's logged answers"
ls -l /var/log/install.resp* 2>&1
cat /var/log/install.resp* 2>/dev/null

sec "T5 fstab (wxallowed, noexec)"
cat /etc/fstab
mount
sec "T5 rc.firsttime and root's mail"
ls -l /etc/rc.firsttime* 2>&1
ls -l /var/mail/root 2>&1
grep '^Subject:' /var/mail/root 2>&1
sec "T5 installurl"
ls -l /etc/installurl 2>&1 && cat /etc/installurl
sec "T5 openbsd.org named in /etc"
grep -rIl 'openbsd\.org' /etc 2>/dev/null
sec "T5 /etc/signify"
ls -l /etc/signify
sec "T5 EFI system partition"
chunk=$(bioctl softraid0 2>/dev/null | sed -n 's/.*<\(sd[0-9]*\)[a-p]>.*/\1/p' | head -1)
root=$(df / | sed -n '2s,^/dev/\(sd[0-9]*\)[a-p].*,\1,p')
disk=${chunk:-$root}
part=$(disklabel $disk 2>/dev/null | sed -n 's/^  \([a-p]\): .*MSDOS.*/\1/p' | head -1)
echo "root on $root, chunk ${chunk:-none}, ESP /dev/$disk$part"
mkdir -p /tmp/pkr-esp
if mount -t msdos -o ro /dev/$disk$part /tmp/pkr-esp; then
	find /tmp/pkr-esp -type f | sort | while read -r f; do
		echo "$(sha256 -q "$f")  $(stat -f %z "$f")  ${f#/tmp/pkr-esp}"
	done
	umount /tmp/pkr-esp
else
	echo "could not mount the ESP"
fi
sec "T5/T9 what the update tools would contact (no network here)"
echo "-- sysupgrade -n"; sysupgrade -n 2>&1 | head -8
echo "-- syspatch -c"; syspatch -c 2>&1 | head -5
echo "-- fw_update -n -v"; fw_update -n -v 2>&1 | head -5
sec "T5 motd"
cat /etc/motd
exit 0
