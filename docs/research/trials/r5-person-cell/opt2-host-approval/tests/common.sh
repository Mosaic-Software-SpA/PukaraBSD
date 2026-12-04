# Sourced by the option 2 session scripts.
set -u
K=/usr/pukara/bin/pukara-kctl
A=/usr/pukara/bin/pukara-approve
I=${PKR_IN:-/tmp/pkr-in/in}
O=${PKR_OUT:-}
failed=0
ok()   { echo "ok: $*"; }
bad()  { echo "FAIL: $*"; failed=1; }
info() { echo "INFO: $*"; }
expect() { case $3 in *"$2"*) ok "$1 [$3]" ;; *) bad "$1: wanted '$2', got [$3]" ;; esac; }
as_alice() { $K as-user 1001 1001 /bin/sh -c "$1" </dev/null 2>&1; }
in_cell() { route -T 101 exec $K cell-exec -d /var/empty 50001 30001 30001 /bin/sh -c "$1" </dev/null 2>&1; }
approved() { # approved NAME: the approved path of alice's file NAME
	$A list 2>/dev/null | awk -v n="$1" '{ m = split($1, p, "/"); if (p[m] == n) print $1 }' | tail -1
}
finish() {
	echo "== end: $($K vexec-status)"
	[ $failed = 0 ] && echo "$1: all checks passed" || echo "$1: SOME CHECKS FAILED"
	exit $failed
}
echo "== state: securelevel $(sysctl -n kern.securelevel), $($K vexec-status), booted $(($(date +%s) - $(sysctl -n kern.boottime))) s ago"
