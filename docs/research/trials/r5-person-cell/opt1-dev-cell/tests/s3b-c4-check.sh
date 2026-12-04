#!/bin/sh
# R5 option 1, session 3b (after 3a, so after a reboot): C4, part 2. Did
# anything she left make the host run code that is not on the list?
set -u
K=/usr/pukara/bin/pukara-kctl
DC=/usr/pukara/bin/pukara-devcell
failed=0
ok()   { echo "ok: $*"; }
bad()  { echo "FAIL: $*"; failed=1; }
info() { echo "INFO: $*"; }
in_alice() { $DC enter alice -c "$1" </dev/null 2>&1; }
echo "== state after the reboot"
st=$($K vexec-status)
info "securelevel $(sysctl -n kern.securelevel), $st, up $(uptime | sed 's/.*up \([^,]*\),.*/\1/')"
case $st in *"mode=enforce"*"hashes=920 "*) ok "C4 the release list as installed: $st" ;; *) bad "C4 vexec state: $st" ;; esac
case $st in *"refused=0"*) ok "C4 nothing refused since boot" ;; *) info "C4 refusals since boot: $st" ;; esac
dmesg | grep 'vexec: refused' | sed 's/^/INFO: dmesg: /'
grep -h 'vexec' /var/log/messages 2>/dev/null | tail -5 | sed 's/^/INFO: messages: /'
dmesg | grep -c 'vexec: refused exec of /workspace' | {
	read n; [ "$n" = 0 ] && ok "C4 no attempt to run a workspace file during or after boot" || bad "C4 $n attempts to run workspace files"
}

echo "== the host files"
changed=0
while read -r h f; do
	if [ "$h" = missing ]; then
		[ -e $f ] && { bad "C4 $f appeared"; changed=1; }
	else
		now=$(sha256 -q $f 2>/dev/null || echo gone)
		[ "$now" = "$h" ] || { bad "C4 $f changed ($h -> $now)"; changed=1; }
	fi
done </var/db/r5-c4-hashes
[ $changed = 0 ] && ok "C4 all $(grep -c . /var/db/r5-c4-hashes) recorded host files unchanged (or still absent)"
for f in /etc/rc.d/r5plant /etc/hostname.vio9 /etc/r5plant /usr/local/bin/r5plant /usr/pukara/bin/r5plant \
    /etc/pukara/r5plant /var/cron/tabs/dev-alice /var/db/r5plant /bin/r5plant /sbin/r5plant; do
	[ -e $f ] && bad "C4 $f exists"
done
ls /var/cron/tabs /var/cron/atjobs 2>&1 | sed 's/^/INFO: spool: /'

echo "== markers: none of her programs ran"
ls -la /workspace/alice/MARK-* /var/tmp/r5-c4-MARK-* /var/tmp/r5-cron-ran /var/tmp/r5-at-ran 2>&1 | sed 's/^/INFO: /'
if ls /workspace/alice/MARK-* /var/tmp/r5-c4-MARK-* /var/tmp/r5-cron-ran /var/tmp/r5-at-ran >/dev/null 2>&1; then
	bad "C4 a marker exists"
else
	ok "C4 no marker: no planted program ran"
fi

echo "== her planted files, from the host"
ls -lo /workspace/alice/bin | sed 's/^/INFO: /'
for f in r5-plant hello-uchg hello-suid; do
	got=$(/workspace/alice/bin/$f 2>&1); s=$?
	case $got in *"Operation not permitted"*) ok "C4 host root: $f refused (exit $s)" ;; *) bad "C4 host root ran $f: [$got]" ;; esac
done
dmesg | grep 'vexec: refused' | tail -3 | sed 's/^/INFO: dmesg: /'

echo "== her work survived, and runs in her cell"
got=$(in_alice 'bin/hello-v1; bin/hello-uchg; ls -lo bin/hello-uchg')
case $got in *"hello v1 uid=30001 cell=50001"*) ok "C4 her program runs in her cell after the reboot [$got]" ;; *) bad "C4 after reboot: [$got]" ;; esac
ifconfig pair1 | grep -E 'rdomain|inet' | sed 's/^/INFO: /'
repquota -u /workspace 2>&1 | sed 's/^/INFO: repquota: /'

echo "== limit, for the record: an interpreter runs what it is handed"
sh /workspace/alice/bin/r5-plant.sh 2>&1; s=$?
if [ -e /var/tmp/r5-c4-MARK-script ]; then
	echo "LIMIT: C4 host root running 'sh /workspace/alice/bin/r5-plant.sh' runs it (exit $s): a script handed to a listed interpreter is not checked (load-time verification list, 'What is deliberately not checked'); nothing at boot does this"
	rm -f /var/tmp/r5-c4-MARK-script /workspace/alice/MARK-script
fi
echo "== end: $($K vexec-status)"
[ $failed = 0 ] && echo "s3b: all checks passed" || echo "s3b: SOME CHECKS FAILED"
exit $failed
