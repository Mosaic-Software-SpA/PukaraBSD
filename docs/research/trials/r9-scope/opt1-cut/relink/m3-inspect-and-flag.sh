#!/bin/sh
# R9-M3, single-user (securelevel 0, vexec off), run with --persist: record
# what the M2 boot left, then
#   - make every relink target whose hash is no longer listed immutable
#     (chflags schg, as install.site does for listed files), and
#   - put library_aslr=NO back, so that the next boot does not relink again
#     (a relink at securelevel 0 would clear the flags once more),
# so that the M4 boot tests the listing rule alone.
set -u
echo "== M3: what the M2 boot left"
sh $PKR_IN/probe.sh
echo "== /var/log/messages, last 150 lines:"
tail -150 /var/log/messages
echo "== /var/log/daemon, last 30 lines:"
tail -30 /var/log/daemon 2>/dev/null
list=/etc/pukara/vexec.manifest
for t in /usr/libexec/ld.so /usr/lib/libc.so.104.0 /usr/lib/libcrypto.so.57.2 \
    /usr/bin/ssh-agent /usr/libexec/smtpd-ca /usr/libexec/smtpd-control \
    /usr/libexec/smtpd-dispatcher /usr/libexec/smtpd-lka \
    /usr/libexec/smtpd-queue /usr/libexec/smtpd-scheduler \
    /usr/libexec/sshd-auth /usr/libexec/sshd-session /usr/sbin/httpd \
    /usr/sbin/smtpd /usr/sbin/sshd; do
	want=$(sed -n "s|^SHA256 ($t) = ||p" $list)
	have=$(sha256 -q $t)
	if [ "$want" != "$have" ]; then
		chflags schg $t && echo "flagged schg (hash not listed): $t"
	fi
done
echo 'library_aslr=NO' >>/etc/rc.conf.local
sync
echo "== M3 after flagging"
sh $PKR_IN/probe.sh
