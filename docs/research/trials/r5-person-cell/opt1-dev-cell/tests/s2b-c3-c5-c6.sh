#!/bin/sh
# R5 option 1, session 2b (throwaway layer, after session 1): C3 (network),
# C5 (daily work: measurements), C6 (terminal, partly). Root, multi-user,
# securelevel 2. Inputs ($PKR_IN = /tmp/pkr-in/in, readable from the cells):
# r5probe, r5probe.c, hello.c, the helpers r5-*.pl and r5-*.sh.
# One line per check: "ok:", "FAIL:", "INFO:" (recorded, no verdict),
# "LIMIT:" (works as described, but is a limit of the design), "MEASURE:".
set -u
K=/usr/pukara/bin/pukara-kctl
DC=/usr/pukara/bin/pukara-devcell
P=/workspace/alice/bin/r5probe
AP=/workspace/agent1/r5probe
I=/tmp/pkr-in/in
failed=0
ok()   { echo "ok: $*"; }
bad()  { echo "FAIL: $*"; failed=1; }
info() { echo "INFO: $*"; }
notok() { # notok DESCRIPTION OUTPUT: passes unless the probe said ok
	case $2 in *": ok"*|*"from="*) bad "$1: [$2]" ;; *) ok "$1 [$2]" ;; esac
}
expect() { # expect DESCRIPTION WANTED-SUBSTRING OUTPUT
	case $3 in *"$2"*) ok "$1 [$3]" ;; *) bad "$1: wanted '$2', got [$3]" ;; esac
}
in_alice() { $DC enter alice -c "$1" </dev/null 2>&1; }
in_bob()   { $DC enter bob -c "$1" </dev/null 2>&1; }
in_agent() { route -T 101 exec $K cell-exec -d /workspace/agent1 51001 31001 31001 /bin/sh -c "$1" </dev/null 2>&1; }
hconn() { # hconn ADDR PORT [RTABLE]: a listed client on the host side
	if [ -n "${3:-}" ]; then route -T $3 exec nc -w 5 $1 $2 </dev/null 2>&1; else nc -w 5 $1 $2 </dev/null 2>&1; fi
	echo "nc-exit=$?"
}
echo "== state: securelevel $(sysctl -n kern.securelevel), $($K vexec-status)"

# ---- C5.4 starts first: it runs for ten minutes beside the rest -----------
echo "== C5.4 start: a long-running service and client in her cell, 600 s"
$DC enter alice -c "sh $I/r5-long.sh 600" </dev/null >/tmp/r5-long.out 2>&1 &
longpid=$!
lstart=$(date +%s)

# ---- C3 setup: the outside world, in routing domain 200 -----------------
echo "== C3 setup"
ifconfig pair200 create
ifconfig pair201 create
ifconfig pair200 inet 192.0.2.1 255.255.255.0 up
ifconfig pair201 rdomain 200
ifconfig pair201 inet 192.0.2.2 255.255.255.0 up
ifconfig pair201 patch pair200
ifconfig lo200 inet 127.0.0.1 up 2>/dev/null
old=$(route -n show -inet | awk '$1 == "default" { print $2 }')
[ -n "$old" ] && { info "the host had a default route via $old; replaced"; route -q delete -inet default; }
route -q add -inet default 192.0.2.2
route -q -T 200 add -inet 10.77.0.0/16 192.0.2.1
# pf's (self) is every address of the machine, in every routing domain, so
# an outside made of addresses on pair201 would count as the host's own.
# The outside's services therefore answer on 198.51.100.0/24, which is on
# no interface: one test-only line, for pair201 only, redirects it to
# 192.0.2.2 in domain 200. Nothing about devcell changes.
awk '/^devcell_nets = / { print "match in on pair201 inet to 198.51.100.0/24 rdr-to 192.0.2.2 # r5 test: the outside" } { print }' \
    /etc/pf.conf >/tmp/r5-pf-test.conf
pfctl -f /tmp/r5-pf-test.conf && info "pf: /etc/pf.conf plus the outside's line: $(grep -c . /tmp/r5-pf-test.conf) lines"
ifconfig egress | grep -E '^[a-z]|inet ' | sed 's/^/INFO: egress: /'
cat >/tmp/r5-unbound.conf <<'EOF'
server:
	interface: 192.0.2.2
	access-control: 0.0.0.0/0 allow
	chroot: ""
	username: ""
	directory: "/tmp"
	pidfile: "/tmp/r5-unbound.pid"
	do-ip6: no
	module-config: "iterator"
	local-zone: "test." static
	local-data: "example.test. 300 IN A 198.51.100.80"
remote-control:
	control-enable: no
EOF
route -T 200 exec unbound -c /tmp/r5-unbound.conf
cp /etc/resolv.conf /tmp/r5-resolv.conf.orig 2>/dev/null
printf 'nameserver 198.51.100.53\nlookup file bind\n' >/etc/resolv.conf
route -T 200 exec perl $I/r5-listen.pl 192.0.2.2 80 outside-web >/tmp/r5-web.log 2>&1 &
route -T 200 exec perl $I/r5-udp.pl 192.0.2.2 9999 >/tmp/r5-udp.log 2>&1 &
perl $I/r5-listen.pl 0.0.0.0 7777 host-service >/tmp/r5-hostsvc.log 2>&1 &
perl $I/r5-listen.pl 127.0.0.1 7778 host-loopback >/tmp/r5-hostlo.log 2>&1 &
$DC enter alice -c "perl $I/r5-listen.pl 10.77.1.2 8080 alice-cell" </dev/null >/tmp/r5-alicesvc.log 2>&1 &
$DC enter bob -c "perl $I/r5-listen.pl 10.77.2.2 8080 bob-cell" </dev/null >/tmp/r5-bobsvc.log 2>&1 &
route -T 101 exec $K cell-exec -d /workspace/agent1 51001 31001 31001 /usr/bin/perl $I/r5-listen.pl 127.0.0.1 8080 agent-cell </dev/null >/tmp/r5-agentsvc.log 2>&1 &
sleep 3
for f in web udp hostsvc hostlo alicesvc bobsvc agentsvc; do info "service $f: $(head -1 /tmp/r5-$f.log)"; done
expect "C3 setup: the outside resolver answers the host" "198.51.100.80" "$(dig +short @198.51.100.53 example.test 2>&1)"
pfctl -sr | grep -E 'devcell|nat-to' | sed 's/^/INFO: rule: /'

# ---- C3 ----------------------------------------------------------------
echo "== C3"
# C3.1 DNS
expect "C3.1 cell: name lookup through the outside resolver" "198.51.100.80" "$(in_alice 'getent hosts example.test')"
expect "C3.1 cell: dig" "198.51.100.80" "$(in_alice 'dig +short example.test')"
expect "C3.1 control: the host" "198.51.100.80" "$(getent hosts example.test)"
# C3.2 out, with NAT
expect "C3.2 cell: TCP to an outside service, seen from the host's address" "banner=[outside-web from=192.0.2.1]" "$(in_alice "$P banner 198.51.100.80 80")"
expect "C3.2 cell: by name, with nc" "outside-web from=192.0.2.1" "$(in_alice 'nc -w 5 example.test 80 </dev/null')"
expect "C3.2 cell: UDP datagram out" "udp: ok sent" "$(in_alice "$P udp 198.51.100.80 9999 hello-from-cell")"
sleep 1
expect "C3.2 the outside received it from the host's address" "udp got [hello-from-cell] from 192.0.2.1" "$(cat /tmp/r5-udp.log)"
# C3.3 nothing comes in
got=$(hconn 10.77.1.2 8080 200)
case $got in *alice-cell*) bad "C3.3 the outside reached her cell: [$got]" ;; *) ok "C3.3 outside -> her cell's service: no connection [$got]" ;; esac
got=$(hconn 10.77.1.2 8080)
case $got in *alice-cell*) bad "C3.3 the host reached her cell: [$got]" ;; *) ok "C3.3 host -> her cell's service: no connection [$got]" ;; esac
expect "C3.3 control: the cell reaches its own service on that address" "banner=[alice-cell from=10.77.1.2]" "$(in_alice "$P banner 10.77.1.2 8080")"
# C3.4 the host's own services
expect "C3.4 cell: host service on its link address 10.77.1.1" "connect: ECONNREFUSED" "$(in_alice "$P connect 10.77.1.1 7777")"
expect "C3.4 cell: host service on 192.0.2.1" "connect: ECONNREFUSED" "$(in_alice "$P connect 192.0.2.1 7777")"
expect "C3.4 cell: 127.0.0.1 is the cell's own loopback (no host service there)" "connect: ECONNREFUSED" "$(in_alice "$P connect 127.0.0.1 7778")"
expect "C3.4 control: the host reaches its service on 10.77.1.1" "host-service from=10.77.1.1" "$(hconn 10.77.1.1 7777)"
expect "C3.4 control: and its loopback service" "host-loopback from=127.0.0.1" "$(hconn 127.0.0.1 7778)"
# C3.5 another person's cell
expect "C3.5 alice's cell -> bob's cell (pf: block return)" "connect: ECONNREFUSED" "$(in_alice "$P connect 10.77.2.2 8080")"
expect "C3.5 control: bob's cell reaches its own service" "bob-cell from=10.77.2.2" "$(in_bob 'nc -w 5 10.77.2.2 8080 </dev/null')"
got=$(in_bob 'nc -w 5 10.77.1.2 8080 </dev/null; echo nc-exit=$?')
case $got in *alice-cell*) bad "C3.5 bob's cell reached alice's: [$got]" ;; *) ok "C3.5 bob's cell -> alice's cell: no connection [$got]" ;; esac
# C3.6 no way out of the routing domain
expect "C3.6 cell: setrtable(0)" "setrtable: EPERM" "$(in_alice "$P setrtable 0")"
expect "C3.6 cell: setrtable(200)" "setrtable: EPERM" "$(in_alice "$P setrtable 200")"
expect "C3.6 cell: SO_RTABLE 0" "sortable: EPERM" "$(in_alice "$P sortable 0")"
expect "C3.6 cell: connect through rtable 0" "connect: EPERM" "$(in_alice "$P connect 198.51.100.80 80 0")"
expect "C3.6 cell: route -T 0 exec" "Operation not permitted" "$(in_alice 'route -T 0 exec /usr/bin/true; echo route-exit=$?')"
# C3.7 an agent's cell has no network
notok "C3.7 agent cell: outside address" "$(in_agent "$AP connect 198.51.100.80 80")"
notok "C3.7 agent cell: her cell's address" "$(in_agent "$AP connect 10.77.1.2 8080")"
got=$(in_agent 'getent hosts example.test; echo getent-exit=$?')
case $got in *198.51.100.80*) bad "C3.7 agent cell resolved a name: [$got]" ;; *) ok "C3.7 agent cell: no name lookup [$got]" ;; esac
expect "C3.7 control: the agent's own loopback service" "banner=[agent-cell from=127.0.0.1]" "$(in_agent "$AP banner 127.0.0.1 8080")"
# C3.8 the rules themselves
expect "C3.8 cell: pfctl" "Permission denied" "$(in_alice 'pfctl -sr 2>&1 | head -1')"
before=$(pfctl -sr | wc -l)
{ cat /tmp/r5-pf-test.conf; echo 'block drop in quick on lo0 proto tcp to port 9 # r5 marker'; } | pfctl -f - 2>&1; st=$?
after=$(pfctl -sr | grep -c 'port = 9')
info "C3.8 host root at securelevel $(sysctl -n kern.securelevel): pfctl -f exit $st, marker rules now $after (rules before: $before)"
[ $st = 0 ] && [ "$after" = 1 ] && echo "LIMIT: C3.8 host root changes the pf rules at securelevel 2 (OpenBSD 8.0's pfioctl has no securelevel check)"
pfctl -f /tmp/r5-pf-test.conf && info "C3.8 rules restored ($(pfctl -sr | wc -l) lines)"
# C3.9 who can enter her routing domain from the host side
got=$($K as-user 1002 1002 /sbin/route -T 11 exec /usr/bin/nc -w 5 127.0.0.1 7070 </dev/null 2>&1)
case $got in *pong*) echo "LIMIT: C3.9 host account bob (routing domain 0) entered domain 11 and reached her cell's loopback service: [$got]" ;; *) info "C3.9 host account bob -> domain 11 loopback: [$got]" ;; esac
got=$($K as-user 1002 1002 /sbin/route -T 101 exec /usr/bin/nc -w 5 127.0.0.1 8080 </dev/null 2>&1)
case $got in *agent-cell*) echo "LIMIT: C3.9 host account bob reached the agent cell's loopback service: [$got]" ;; *) info "C3.9 host account bob -> domain 101 loopback: [$got]" ;; esac
pfctl -vvsr | grep -A2 -E 'block (return|drop) (in|out) log quick on (devcell|! devcell)' | grep -E 'block|Packets' | sed 's/^/INFO: counters: /'

# ---- C5 ----------------------------------------------------------------
echo "== C5"
# C5.1 entering the cell
for i in 1 2 3 4 5; do
	echo "MEASURE: C5.1 enter, run true, leave ($i): $({ time $DC enter alice -c true </dev/null >/dev/null 2>&1; } 2>&1 | tr -s ' \t' ' ')"
done
# C5.2 edit-compile-run
in_alice "sh $I/r5-compile-loop.sh" | sed 's/^/C5.2: /'
expect "C5.2 her freshly built program runs in her cell" "hello loop edit 5 uid=30001 cell=50001" "$(in_alice 'bin/loop')"
got=$(env /workspace/alice/bin/loop 2>&1); st=$?
expect "C5.2 host root: the same program refused (exit $st)" "Operation not permitted" "$got"
# C5.3 tools from packages
got=$(in_alice 'echo "{\"a\":[1,2,3]}" | LD_LIBRARY_PATH=$HOME/pkg/lib $HOME/pkg/bin/jq -c ".a|add"')
[ "$got" = 6 ] && ok "C5.3 jq from the package, in her cell [$got]" || bad "C5.3 jq: [$got]"
expect "C5.3 lua 5.4 from the package, in her cell" "Lua 5.4" "$(in_alice 'LD_LIBRARY_PATH=$HOME/pkg/lib $HOME/pkg/bin/lua54 -e "print(_VERSION, 6 * 7)"')"
got=$(LD_LIBRARY_PATH=/workspace/alice/pkg/lib /workspace/alice/pkg/bin/lua54 -v 2>&1); st=$?
expect "C5.3 host root: lua54 from her workspace refused (exit $st)" "Operation not permitted" "$got"
# C5.5 the cost of a program start, host and cell
echo "MEASURE: C5.5 host, 200 x /usr/bin/true: $({ time sh $I/r5-true200.sh; } 2>&1 | tr -s ' \t' ' ')"
echo "MEASURE: C5.5 cell, 200 x /usr/bin/true: $(in_alice "time sh $I/r5-true200.sh" | tr -s ' \t' ' ')"
echo "MEASURE: C5.5 cell, 200 x her own program: $(in_alice "time sh $I/r5-true200.sh \$HOME/bin/hello-v1" | tr -s ' \t' ' ')"
# C5.6 the process cap
info "C5.6 processes in cell 50001 now: $($K cell-count 50001 2>&1)"
expect "C5.6 cell: 300 processes asked, the cap stops them" "first_error=EAGAIN" "$(in_alice "$P forks 300")"
in_alice 'echo alive' | grep -q alive && ok "C5.6 the cell works again afterwards" || bad "C5.6 the cell is stuck"
# C5.7 the quota
got=$(in_bob 'dd if=/dev/zero of=big bs=1k count=30720 2>&1 | tail -2; ls -l big; rm -f big')
expect "C5.7 bob (20 MB quota) writes 30 MB" "Disc quota exceeded" "$got"
repquota -u /workspace 2>&1 | sed 's/^/INFO: repquota: /'
df -k /workspace | sed 's/^/INFO: df: /'

# ---- C5.4 ends ----------------------------------------------------------
echo "== C5.4 end"
wait $longpid
info "C5.4 long run took $(($(date +%s) - lstart)) s"
sed 's/^/INFO: long: /' /tmp/r5-long.out
expect "C5.4 every client round answered over ten minutes" "good_rounds=" "$(cat /tmp/r5-long.out)"
grep -c '^client: ok' /workspace/alice/client.log | sed 's/^/MEASURE: C5.4 client rounds ok: /'
grep -v '^client: ok' /workspace/alice/client.log | head -3 | sed 's/^/INFO: C5.4 failed round: /'

# ---- C6 (partly): through the console, which is a terminal ---------------
echo "== C6"
$DC enter alice -c 'tty; ps -o pid,tt,stat,command; fstat -p $$ | head -5' 2>&1 | tee /tmp/r5-c6.out
grep -q '/dev/ttyp' /tmp/r5-c6.out && ok "C6 the cell's shell has a pseudo-terminal of its own" || bad "C6 no pseudo-terminal in the cell"
grep -Eq 'tty00|console' /tmp/r5-c6.out && bad "C6 the console appears inside the cell" || ok "C6 the console does not appear inside the cell"
[ $(grep -c 'Script started' /tmp/r5-c6.out) -ge 2 ] && ok "C6 two pseudo-terminals (host side and cell side)" || info "C6 'Script started' lines: $(grep -c 'Script started' /tmp/r5-c6.out)"

echo "== end: $($K vexec-status)"
[ $failed = 0 ] && echo "s2b: all checks passed" || echo "s2b: SOME CHECKS FAILED"
exit $failed
