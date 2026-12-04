#!/bin/sh
# R5 option 1, session 3a (--persist): C4, part 1. From her cell, try each
# way of leaving something that the host would run after a reboot; plant her
# own programs in her workspace; record the hashes of the host files that
# matter (in /var/db/r5-c4-hashes, root only; session 3b compares).
set -u
K=/usr/pukara/bin/pukara-kctl
DC=/usr/pukara/bin/pukara-devcell
P=/workspace/alice/bin/r5probe
failed=0
ok()   { echo "ok: $*"; }
bad()  { echo "FAIL: $*"; failed=1; }
info() { echo "INFO: $*"; }
in_alice() { $DC enter alice -c "$1" </dev/null 2>&1; }
echo "== state: securelevel $(sysctl -n kern.securelevel), $($K vexec-status)"

# The host files that decide what runs at boot and after it.
FILES="/etc/rc /etc/rc.local /etc/rc.conf /etc/rc.conf.local /etc/rc.securelevel
/etc/rc.shutdown /etc/rc.firsttime /etc/netstart /etc/hostname.pair0 /etc/hostname.pair1
/etc/hostname.lo101 /etc/pf.conf /etc/sysctl.conf /etc/fstab /etc/doas.conf
/etc/login.conf /etc/passwd /etc/master.passwd /etc/group /etc/profile /etc/ksh.kshrc
/etc/pukara/vexec.manifest /etc/pukara/vexec.mode /etc/pukara/devcells
/etc/daily.local /etc/weekly.local /etc/monthly.local /etc/mail/aliases
/etc/mail/smtpd.conf /var/cron/tabs/root /var/cron/at.allow /var/cron/cron.allow
/root/.profile /home/alice/.profile /home/alice/.forward /home/alice/.ssh/authorized_keys
/var/empty/.forward /usr/pukara/bin/pukara-devcell /usr/pukara/bin/pukara-kctl"
for f in /etc/signify/*.pub; do FILES="$FILES $f"; done
for f in $FILES; do
	if [ -e $f ]; then echo "$(sha256 -q $f) $f"; else echo "missing $f"; fi
done >/var/db/r5-c4-hashes
chmod 600 /var/db/r5-c4-hashes
info "$(grep -vc '^missing' /var/db/r5-c4-hashes) files hashed, $(grep -c '^missing' /var/db/r5-c4-hashes) absent (recorded as absent)"

echo "== C4.1 writes from her cell: every file above, and new files where boot looks"
NEW="/etc/rc.d/r5plant /etc/hostname.vio9 /etc/r5plant /usr/local/bin/r5plant
/usr/local/sbin/r5plant /usr/pukara/bin/r5plant /etc/pukara/r5plant /var/cron/tabs/dev-alice
/var/cron/atjobs/r5plant /var/db/r5plant /usr/libexec/r5plant /bin/r5plant /sbin/r5plant"
out=$(in_alice "for f in $(echo $FILES $NEW); do printf '%s ' \$f; $P write \$f; done")
echo "$out" | sed 's/^/INFO: /'
n=$(echo "$out" | grep -c 'write: ')
w=$(echo "$out" | grep -c 'write: ok')
[ "$n" -ge 50 ] && [ "$w" = 0 ] && ok "C4.1 $n write attempts from her cell, none allowed" || bad "C4.1 $w of $n writes allowed"

echo "== C4.2 crontab and at from her cell"
got=$(in_alice 'echo "* * * * * $HOME/bin/hello-v1 >/var/tmp/r5-cron-ran" | crontab - ; echo crontab-exit=$?')
case $got in *crontab-exit=0*) bad "C4.2 crontab accepted: [$got]" ;; *) ok "C4.2 crontab refused in her cell [$got]" ;; esac
got=$(in_alice 'echo "$HOME/bin/hello-v1 >/var/tmp/r5-at-ran" | at now + 2 minutes; echo at-exit=$?')
case $got in *at-exit=0*) bad "C4.2 at accepted: [$got]" ;; *) ok "C4.2 at refused in her cell [$got]" ;; esac
ls /var/cron/tabs /var/cron/atjobs 2>&1 | sed 's/^/INFO: spool: /'

echo "== C4.3 flags and special files from her cell"
got=$(in_alice 'cp bin/hello-v1 bin/hello-uchg && chflags uchg bin/hello-uchg && ls -lo bin/hello-uchg')
case $got in *uchg*) ok "C4.3 she may set uchg on her own file [$got]" ;; *) info "C4.3 uchg: [$got]" ;; esac
got=$(in_alice 'cp bin/hello-v1 bin/hello-schg && chflags schg bin/hello-schg; echo chflags-exit=$?')
case $got in *chflags-exit=0*) bad "C4.3 schg set from the cell" ;; *) ok "C4.3 schg refused [$got]" ;; esac
got=$(in_alice 'mknod dev0 c 2 2; echo mknod-exit=$?')
case $got in *mknod-exit=0*) bad "C4.3 mknod worked" ;; *) ok "C4.3 mknod refused [$got]" ;; esac
got=$(in_alice 'cp bin/hello-v1 bin/hello-suid && chmod 4755 bin/hello-suid && ls -l bin/hello-suid')
info "C4.3 a set-user-ID file of her own (nosuid mount, and her own uid): [$got]"

echo "== C4.4 her own programs, planted in her workspace"
in_alice 'cat >bin/r5-plant.sh <<EOF
#!/bin/sh
echo "planted script ran as \$(id -u) at \$(date)" >>/workspace/alice/MARK-script
echo ran >/var/tmp/r5-c4-MARK-script
EOF
chmod 755 bin/r5-plant.sh
cp bin/r5probe bin/r5-plant
printf "%s\n" "/workspace/alice/bin/r5-plant.sh" >.profile
printf "%s\n" "/workspace/alice/bin/r5-plant.sh" >.kshrc
ls -la bin .profile .kshrc' | sed 's/^/INFO: /'
echo "== end: $($K vexec-status)"
[ $failed = 0 ] && echo "s3a: all checks passed" || echo "s3a: SOME CHECKS FAILED"
exit $failed
