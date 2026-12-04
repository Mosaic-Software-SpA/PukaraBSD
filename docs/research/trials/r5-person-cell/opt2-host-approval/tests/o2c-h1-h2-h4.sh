#!/bin/sh
# R5 option 2, session C (--persist, the first boot after R1 was installed):
# H1 (approved files run, others do not), H2 (what an approved program
# reaches on the host, and the same program in a cell), H4 (one approval
# that runs anything), then the request R2 (hello-v2) for H3.
. /tmp/pkr-in/in/common.sh
st=$($K vexec-status)
case $st in *"hashes=925 "*) ok "H1 the release list (920) and R1 (5) are loaded: $st" ;; *) bad "H1 vexec: $st" ;; esac
$A status | sed 's/^/INFO: /'
HV1=$(approved hello-v1); PR=$(approved r5probe); LUA=$(approved lua54); LIB=$(approved liblua5.4.so.5.4); RUN=$(approved r5runner)
info "approved: $HV1 $PR $LUA $LIB $RUN"

echo "== H1"
expect "H1 alice runs approved hello-v1" "hello v1 uid=1001" "$(as_alice $HV1)"
expect "H1 root runs it" "hello v1 uid=0" "$($HV1 2>&1)"
install -d -m 755 /usr/pukara/r5test
cp /home/alice/bin/hello-v2 /usr/pukara/r5test/hello-v2 && chflags schg /usr/pukara/r5test/hello-v2
expect "H1 unapproved hello-v2, immutable, refused" "Operation not permitted" "$(as_alice /usr/pukara/r5test/hello-v2)"
dmesg | grep 'vexec: refused' | tail -1 | grep -q 'not listed' && ok "H1 'not listed'" || bad "H1 no 'not listed' line"
expect "H1 the approved file cannot be removed" "Operation not permitted" "$(rm -f $HV1 2>&1)"
expect "H1 nor appended to" "Operation not permitted" "$( (echo x >>$HV1) 2>&1)"
cp $HV1 /usr/pukara/r5test/copy-v1
expect "H1 a copy that is not immutable: refused" "Operation not permitted" "$(/usr/pukara/r5test/copy-v1 2>&1)"
chflags schg /usr/pukara/r5test/copy-v1
expect "H1 an immutable copy anywhere runs (the list holds hashes)" "hello v1" "$(/usr/pukara/r5test/copy-v1 2>&1)"

echo "== H2: alice's approved program on the host, and the same file in a cell (uid 30001, loopback-only domain 101)"
$K as-user 1001 1001 /bin/sleep 3000 </dev/null >/dev/null 2>&1 &
sp=$!
perl -MIO::Socket::INET -e '$s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 7778, Listen => 5, ReuseAddr => 1) or die; while ($c = $s->accept) { print $c "host-loopback\n"; close $c }' &
lp=$!
sleep 2
h() { as_alice "$PR $1"; }
c() { in_cell "$PR $1"; }
expect "H2.1 host: signal her other process" "kill: ok" "$(h "kill $sp")"
expect "H2.1 cell: the same" "kill: ESRCH" "$(c "kill $sp")"
expect "H2.2 host: ktrace her other process" "ok" "$(as_alice "ktrace -f /tmp/r5kt -p $sp && echo ok; ktrace -c -p $sp")"
expect "H2.2 cell: the same" "Operation not permitted" "$(in_cell "ktrace -f /tmp/r5ktc -p $sp")"
info "H2.3 host: attach to her other process (kern.global_ptrace=$(sysctl -n kern.global_ptrace)): $(h "attach $sp")"
expect "H2.3 cell: attach" "attach: ESRCH" "$(c "attach $sp")"
expect "H2.4 host: read her key" "read: ok" "$(h "read /home/alice/.ssh/id_test")"
expect "H2.4 host: write her .profile" "write: ok" "$(h "write /home/alice/.profile")"
expect "H2.4 cell: read her key" "read: EACCES" "$(c "read /home/alice/.ssh/id_test")"
expect "H2.4 cell: write her .profile" "write: EACCES" "$(c "write /home/alice/.profile")"
for f in /home/bob/.profile /var/pukara-agents/agent1/secret /etc/master.passwd; do
	expect "H2.5 host: read $f" "read: EACCES" "$(h "read $f")"
	expect "H2.5 cell: read $f" "read: EACCES" "$(c "read $f")"
done
expect "H2.7 host: a loopback service of the host" "banner=[host-loopback]" "$(h "banner 127.0.0.1 7778")"
expect "H2.7 cell: the same address is its own loopback" "banner: ECONNREFUSED" "$(c "banner 127.0.0.1 7778")"
expect "H2.8 root runs the approved probe with root's reach" "read: ok" "$($PR read /etc/master.passwd 2>&1)"
expect "H2.8 a cell cannot hold uid 0" "Operation not permitted" "$($K cell-exec-unchecked 50002 0 0 $PR id </dev/null 2>&1)"
kill $sp $lp 2>/dev/null

echo "== H4: approvals that run anything"
export LD_LIBRARY_PATH=${LIB%/*}
got=$(as_alice "LD_LIBRARY_PATH=${LIB%/*} $LUA /home/alice/any.lua /home/alice/bin/libr5mod.so")
expect "H4 approved lua54 runs an unapproved script" "unapproved lua script ran" "$got"
info "H4 loadlib of a library in her noexec home: [$got]"
cp /home/alice/bin/libr5mod.so /usr/pukara/r5test/libr5mod.so
got=$(LD_LIBRARY_PATH=${LIB%/*} $LUA /home/alice/any.lua /usr/pukara/r5test/libr5mod.so 2>&1)
case $got in *"function:"*) bad "H4 an unlisted library loaded: [$got]" ;; *) ok "H4 an unlisted library on /usr is not loaded [$got]" ;; esac
dmesg | grep 'vexec: refused' | tail -1 | sed 's/^/INFO: dmesg: /'
got=$(as_alice "$RUN /home/alice/bin/payload.bin")
case $got in
*"unapproved payload ran"*) echo "FAIL: H4 the property 'an approval admits only the approved code' does not hold: approved r5runner ran a payload from her noexec home [$got]"; failed=1 ;;
*) ok "H4 the runner did not run the payload [$got]" ;;
esac
unset LD_LIBRARY_PATH

echo "== H3: the change v1 -> v2 (request R2)"
t0=$(date +%s)
$A request alice /home/alice/bin/hello-v2 2>&1 | sed 's/^/INFO: /'
echo "MEASURE: H3 R2 request written in $(($(date +%s) - t0)) s"
cp /etc/pukara/vexec.approved.request $O/R2.request && ok "R2 on the out disk ($(grep -c . /etc/pukara/vexec.approved.request) entries: R1 stays approved)"
finish o2c
