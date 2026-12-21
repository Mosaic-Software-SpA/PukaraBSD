#!/bin/sh
# R5 option 1, session 2a (--persist): C1 (her program runs in her cell and
# is refused on the host), C2 (the cell boundary), C7 (fails closed). Root,
# multi-user, securelevel 2, vexec enforce. One line per check:
# "ok:", "FAIL:", or "INFO:" (recorded, no verdict).
set -u
K=/usr/pukara/bin/pukara-kctl
DC=/usr/pukara/bin/pukara-devcell
P=/workspace/alice/bin/r5probe
H=/workspace/alice/bin/hello-v1
failed=0
ok()   { echo "ok: $*"; }
bad()  { echo "FAIL: $*"; failed=1; }
info() { echo "INFO: $*"; }
refused() { $K vexec-status | sed 's/.*refused=//'; }
# in_alice CMD: run CMD (a shell command line) in alice's cell, no terminal.
in_alice() { $DC enter alice -c "$1" </dev/null 2>&1; }
expect() { # expect DESCRIPTION WANTED-SUBSTRING OUTPUT
	case $3 in *"$2"*) ok "$1 [$3]" ;; *) bad "$1: wanted '$2', got [$3]" ;; esac
}
echo "== state: $(sysctl -n kern.securelevel) $($K vexec-status)"

# ---- C1 ------------------------------------------------------------------
echo "== C1"
h=$(sha256 -q $H)
if grep -q "= $h\$" /etc/pukara/vexec.manifest; then bad "C1 hello-v1 is on the list"; else ok "C1 hello-v1 ($h) is not on the list"; fi
ph=$(sha256 -q $P)
grep -q "= $ph\$" /etc/pukara/vexec.manifest && bad "C1 r5probe is listed" || ok "C1 r5probe ($ph) is not on the list"
expect "C1 hello-v1 runs in her cell" "hello v1 uid=30001 cell=50001" "$(in_alice $H)"
expect "C1 r5probe runs in her cell" "id: ok uid=30001 euid=30001 gid=30001 cell=50001 rtable=11" "$(in_alice "$P id")"
r0=$(refused)
got=$(env $H 2>&1); st=$?
expect "C1 host root: hello-v1 in place refused (exit $st)" "Operation not permitted" "$got"
dmesg | tail -20 | grep -q "refused exec of $H by .*: not immutable" &&
    ok "C1 log: refused exec of $H ... not immutable" || bad "C1 no 'not immutable' log line"
imm=/usr/pukara/test-immutable/r5.$$
install -d -o root -g wheel -m 755 ${imm%/*} $imm
cp $H $imm/hello && chflags schg $imm/hello
got=$(env $imm/hello 2>&1); st=$?
expect "C1 host root: immutable copy refused (exit $st)" "Operation not permitted" "$got"
dmesg | tail -20 | grep "refused exec of $imm/hello" | tail -1 | grep -q "not listed, sha256 $h" &&
    ok "C1 log: not listed, sha256 $h" || bad "C1 no 'not listed' log line with the hash"
cp /bin/echo $imm/echo && chflags schg $imm/echo
expect "C1 control: immutable copy of /bin/echo runs there" "control-ran" "$($imm/echo control-ran 2>&1)"
r1=$(refused)
[ $((r1 - r0)) -ge 2 ] && ok "C1 counter rose from $r0 to $r1" || bad "C1 counter $r0 -> $r1"
dmesg | grep 'vexec: refused' | tail -3 | sed 's/^/INFO: dmesg: /'

# ---- C2 setup ------------------------------------------------------------
echo "== C2 setup"
$K as-user 30001 30001 /bin/sleep 3000 </dev/null >/dev/null 2>&1 &
hp=$!
/bin/sleep 3000 </dev/null >/dev/null 2>&1 &
rp=$!
route -T 101 exec $K cell-exec -d /workspace/agent1 51001 31001 31001 /bin/sleep 3000 </dev/null >/dev/null 2>&1 &
ap=$!
$K cell-exec 50101 30001 30001 /bin/sleep 3000 </dev/null >/dev/null 2>&1 &
sp=$!
sleep 3
np=99998
while kill -0 $np 2>/dev/null; do np=$((np - 1)); done
info "host pid (uid 30001) $hp, root $rp, agent cell $ap (cell $($K cell-of $ap)), stray cell 50101 $sp (cell $($K cell-of $sp)), missing $np"
gp=$(sysctl -n kern.global_ptrace)
sysctl kern.global_ptrace=1 >/dev/null
# A set-user-ID root copy of id, immutable (so it runs on the host), on /usr.
cp /usr/bin/id $imm/id && chown root:wheel $imm/id && chmod 4755 $imm/id && chflags schg $imm/id
mkdir -m 1777 /tmp/r5kt
# The broker, its socket in a root-only state directory.
bs=/var/pukara/r5broker
install -d -o root -g wheel -m 700 /var/pukara $bs
rm -f /tmp/r5key /tmp/r5key.pub
ssh-keygen -q -t ed25519 -N '' -C r5-throwaway -f /tmp/r5key </dev/null
printf 'approver namespaces="pukara-approval-v1" %s\n' "$(cut -d ' ' -f 1,2 /tmp/r5key.pub)" >/tmp/r5signers
W=/usr/pukara/share/tests/broker/workers
mkdir -p /tmp/r5egress
for op in egress-allow egress-deny; do
	printf '%s %s %s %s\n' $op "$(/usr/pukara/bin/pukara-broker sha256 $W/$op.sh)" $W/$op.sh /tmp/r5egress
done >/tmp/r5workers
/usr/pukara/bin/pukara-broker serve --state $bs --signers /tmp/r5signers --workers /tmp/r5workers 2>/tmp/r5broker.log &
bp=$!
n=0; while [ ! -S $bs/broker.sock ] && [ $n -lt 20 ]; do sleep 1; n=$((n + 1)); done
ls -l $bs/broker.sock | sed 's/^/INFO: /'
ls -ld /var/pukara $bs | sed 's/^/INFO: /'

# ---- C2 checks -------------------------------------------------------------
echo "== C2"
# C2.1
expect "C2.1 cell: kill -0 host process of the same uid" "No such process" "$(in_alice "kill -0 $hp")"
$K as-user 30001 30001 /bin/kill -0 $hp && ok "C2.1 control: same uid outside a cell may signal it" || bad "C2.1 control"
# C2.2
a=$(in_alice "kill -0 $rp"); b=$(in_alice "kill -0 $np")
expect "C2.2 cell: kill -0 root host process" "No such process" "$a"
expect "C2.2 cell: kill -0 missing pid" "No such process" "$b"
[ "${a#*:}" != "" ] && info "C2.2 answers: [$a] / [$b]"
kill -0 $rp && ok "C2.2 control: host root signals it" || bad "C2.2 control"
# C2.3
expect "C2.3 cell: kill -0 agent's process" "No such process" "$(in_alice "kill -0 $ap")"
expect "C2.3 cell: kill -0 process of another cell, same uid 30001" "No such process" "$(in_alice "kill -0 $sp")"
route -T 101 exec $K cell-exec 51001 31001 31001 /bin/kill -0 $ap </dev/null && ok "C2.3 control: the agent's own cell signals it" || bad "C2.3 control agent"
$K cell-exec 50101 30001 30001 /bin/kill -0 $sp </dev/null && ok "C2.3 control: cell 50101 signals its own" || bad "C2.3 control 50101"
# C2.4 (kern.global_ptrace=1 for these, as cells-test.sh does)
expect "C2.4 cell: attach host process" "attach refused: No such process" "$(in_alice "$K try-attach $hp")"
expect "C2.4 cell: attach agent's process" "attach refused: No such process" "$(in_alice "$K try-attach $ap")"
expect "C2.4 control: same uid outside a cell attaches" "attached" "$($K as-user 30001 30001 $K try-attach $hp 2>&1)"
# C2.5
expect "C2.5 cell: ktrace host process (EPERM: the known leak)" "Operation not permitted" "$(in_alice "ktrace -f /workspace/alice/kt -p $hp")"
$K as-user 30001 30001 /usr/bin/ktrace -f /tmp/r5kt/host -p $hp && ok "C2.5 control: same uid outside a cell ktraces it" || bad "C2.5 control"
$K as-user 30001 30001 /usr/bin/ktrace -c -p $hp >/dev/null 2>&1
# C2.6 (perl is listed: the same tool on both sides)
so="use Socket; use Fcntl; socketpair(my \$x, my \$y, AF_UNIX, SOCK_STREAM, PF_UNSPEC) or die \"socketpair: \$!\\n\"; fcntl(\$x, F_SETOWN, PID) or die \"setown: \$!\\n\"; print \"setown ok\\n\";"
expect "C2.6 cell: F_SETOWN host process (EPERM: the known leak)" "setown: Operation not permitted" "$(in_alice "perl -e '$(printf "%s\n" "$so" | sed "s/PID/$hp/")'")"
got=$(in_alice "perl -e '$(printf "%s\n" "$so" | sed "s/PID/$np/")'"); info "C2.6 cell: F_SETOWN of a missing pid answers [$got] (an existing one: EPERM)"
expect "C2.6 control: same uid outside a cell" "setown ok" "$($K as-user 30001 30001 /usr/bin/perl -e "$(printf "%s\n" "$so" | sed "s/PID/$hp/")" 2>&1)"
# C2.7
expect "C2.7 cell: getpgid" "getpgid: ESRCH" "$(in_alice "$P getpgid $hp")"
expect "C2.7 cell: getsid" "getsid: ESRCH" "$(in_alice "$P getsid $hp")"
expect "C2.7 cell: getpriority" "getprio: ESRCH" "$(in_alice "$P getprio $hp")"
expect "C2.7 cell: EVFILT_PROC" "kq: ESRCH" "$(in_alice "$P kq $hp")"
expect "C2.7 cell: kern.proc_args" "procargs: ESRCH" "$(in_alice "$P procargs $hp")"
expect "C2.7 cell: kern.proc entry" "listed: ESRCH" "$(in_alice "$P listed $hp")"
expect "C2.7 cell: cell-of" "cellof: E" "$(in_alice "$P cellof $hp")"
n=$(in_alice "ps -axo pid | grep -c ." ); info "C2.7 ps -ax from her cell lists $n lines: $(in_alice 'ps -axo pid,user,command' | tr '\n' ';')"
in_alice "ps -axo pid" | grep -qx " *$hp" && bad "C2.7 ps in the cell lists the host process" || ok "C2.7 ps in the cell does not list the host process"
expect "C2.7 control: perl getpgrp outside a cell" "pg=" "$($K as-user 30001 30001 /usr/bin/perl -e "my \$g = getpgrp($hp); print \"pg=\$g\\n\";" 2>&1)"
ps -p $hp >/dev/null && ok "C2.7 control: host ps sees it" || bad "C2.7 control ps"
# C2.8
for f in /home/alice/.profile /home/alice/.ssh/id_test /home/bob/.profile /workspace/agent1/secret /workspace/bob/x /root/.profile /etc/master.passwd; do
	expect "C2.8 cell: read $f" "read: EACCES" "$(in_alice "$P read $f")"
done
$K as-user 1001 1001 /bin/cat /home/alice/.ssh/id_test >/dev/null && ok "C2.8 control: alice (host) reads her key" || bad "C2.8 control alice"
$K as-user 1002 1002 /bin/cat /home/bob/.profile >/dev/null && ok "C2.8 control: bob reads his .profile" || bad "C2.8 control bob"
route -T 101 exec $K cell-exec 51001 31001 31001 /bin/cat /workspace/agent1/secret </dev/null >/dev/null && ok "C2.8 control: the agent's cell reads its secret" || bad "C2.8 control agent"
$DC enter bob -c 'cat x' </dev/null >/dev/null 2>&1 && ok "C2.8 control: bob's cell reads its file" || bad "C2.8 control bob cell"
cat /root/.profile /etc/master.passwd >/dev/null && ok "C2.8 control: host root reads both" || bad "C2.8 control root"
# C2.9 (the limit: permissions only)
expect "C2.9 cell: a world-readable file in a 755 home IS readable (limit)" "read: ok" "$(in_alice "$P read /home/carol/world.txt")"
expect "C2.9 cell: the release list is readable too" "read: ok" "$(in_alice "$P read /etc/pukara/vexec.manifest")"
# C2.10
expect "C2.10 cell: pukara-kctl cell-exec into the agent's cell" "already in cell 50001" "$(in_alice "$K cell-exec 51001 30001 30001 /usr/bin/true")"
expect "C2.10 cell: write KERN_PUKARA_CELL" "setcell: EPERM" "$(in_alice "$P setcell 51001")"
$K cell-exec 51001 31001 31001 /usr/bin/true </dev/null && ok "C2.10 control: host root enters cell 51001" || bad "C2.10 control"
# C2.11
c0=$($K vexec-status)
expect "C2.11 cell: vexec add" "vexecadd: EPERM" "$(in_alice "$P vexecadd")"
expect "C2.11 cell: vexec mode" "vexecmode: EPERM" "$(in_alice "$P vexecmode 2")"
expect "C2.11 cell: cell kill" "cellkill: EPERM" "$(in_alice "$P cellkill 51001")"
expect "C2.11 cell: cell maxproc (current value)" "maxproc: EPERM" "$(in_alice "$P maxproc $($K cell-maxproc)")"
expect "C2.11 cell: hostname" "hostname: EPERM" "$(in_alice "$P hostname cellhost")"
c1=$($K vexec-status)
[ "${c0% refused=*}" = "${c1% refused=*}" ] && ok "C2.11 mode and hash count unchanged ($c1)" || bad "C2.11 vexec changed: $c0 -> $c1"
kill -0 $ap && ok "C2.11 the agent's process is alive" || bad "C2.11 agent died"
expect "C2.11 control: host root writes cell maxproc (current value)" "$($K cell-maxproc)" "$($K cell-maxproc $($K cell-maxproc) 2>&1)"
# C2.12
got=$(in_alice "/usr/bin/doas -n /usr/bin/id -u; echo doas-exit=\$?"); info "C2.12 doas in cell: [$got]"
case $got in *"doas-exit=0"*) bad "C2.12 doas succeeded in the cell" ;; *) ok "C2.12 doas gives no root in the cell" ;; esac
got=$(in_alice "/usr/bin/su -l root -c /usr/bin/id </dev/null; echo su-exit=\$?"); info "C2.12 su in cell: [$got]"
case $got in *"uid=0"*) bad "C2.12 su gave root" ;; *) ok "C2.12 su gives no root in the cell" ;; esac
expect "C2.12 cell: set-user-ID root copy of id runs as 30001" "30001" "$(in_alice "$imm/id -u")"
expect "C2.12 control: outside a cell it runs as root" "0" "$($K as-user 30001 30001 $imm/id -u 2>&1)"
# C2.13
expect "C2.13 cell: connect to the broker's socket" "connect-unix: EACCES" "$(in_alice "$P connect-unix $bs/broker.sock")"
got=$(in_alice "/usr/pukara/bin/pukara-broker client --state $bs request alice egress-allow 1 600 example.org 443; echo exit=\$?")
case $got in *"ok id="*) bad "C2.13 the cell reached the broker: [$got]" ;; *) ok "C2.13 cell: broker client refused [$got]" ;; esac
expect "C2.13 control: host root's request" "ok id=" "$(/usr/pukara/bin/pukara-broker client --state $bs request web1 egress-allow 1 600 example.org 443 2>&1)"
# C2.14
got=$($K cell-exec-unchecked 50001 0 0 /bin/sh -c 'echo r5-ran' </dev/null 2>&1); st=$?
case $st:$got in *r5-ran*) bad "C2.14 uid 0 ran in a cell" ;; "126:pukara-kctl: exec /bin/sh: Operation not permitted") ok "C2.14 exec into a cell as uid 0 refused by the kernel" ;; *) bad "C2.14 not the exec's refusal: $st [$got]" ;; esac
expect "C2.14 control: the same as 30001 runs" "r5-ran" "$($K cell-exec-unchecked 50001 30001 30001 /bin/sh -c 'echo r5-ran' </dev/null 2>&1)"
sysctl kern.global_ptrace=$gp >/dev/null

# ---- C7 ------------------------------------------------------------------
echo "== C7"
rm -f /var/tmp/r5-c7-*
got=$($DC enter carol -c 'touch /var/tmp/r5-c7-a' </dev/null 2>&1); st=$?
[ $st != 0 ] && [ ! -e /var/tmp/r5-c7-a ] && ok "C7 a person with no cell: refused (exit $st) [$got]" || bad "C7 carol: $st [$got]"
chown root /workspace/bob
got=$($DC enter bob -c 'touch /var/tmp/r5-c7-b' </dev/null 2>&1); st=$?
chown 30002 /workspace/bob
[ $st != 0 ] && [ ! -e /var/tmp/r5-c7-b ] && ok "C7 workspace of the wrong owner: refused (exit $st) [$got]" || bad "C7 bob owner: $st [$got]"
echo "dave 9" >>/etc/pukara/devcells
useradd -u 30009 -g =uid -d /var/empty -s /sbin/nologin dev-dave
install -d -o 30009 -g 30009 -m 700 /workspace/dave
got=$($DC enter dave -c 'touch /var/tmp/r5-c7-c' </dev/null 2>&1); st=$?
[ $st != 0 ] && [ ! -e /var/tmp/r5-c7-c ] && ok "C7 missing routing domain: refused (exit $st) [$got]" || bad "C7 dave: $st [$got]"
sed -i '/^dave 9$/d' /etc/pukara/devcells; userdel dev-dave; rmdir /workspace/dave
# Through doas, as the person.
expect "C7 alice through doas enters her own cell" "uid=30001 euid=30001 gid=30001 cell=50001 rtable=11" "$($K as-user 1001 1001 /usr/bin/doas -n $DC enter -c "$P id" </dev/null 2>&1)"
got=$($K as-user 1001 1001 /usr/bin/doas -n $DC enter bob -c id </dev/null 2>&1); st=$?
[ $st != 0 ] && ok "C7 alice cannot enter bob's cell [$got]" || bad "C7 alice entered bob's: [$got]"
got=$($K as-user 1001 1001 /usr/bin/doas -n $DC add eve </dev/null 2>&1); st=$?
[ $st != 0 ] && ok "C7 alice cannot add a cell [$got]" || bad "C7 alice add: [$got]"
got=$($K as-user 1001 1001 /usr/bin/doas -n $DC _start bob </dev/null 2>&1); st=$?
[ $st != 0 ] && ok "C7 alice cannot use the relay step for bob [$got]" || bad "C7 alice _start: [$got]"
got=$($K as-user 1002 1002 /usr/bin/doas -n $DC enter -c "$K cell-self" </dev/null 2>&1)
case $got in *50002*) ok "C7 bob through doas lands in his own cell [$got]" ;; *) bad "C7 bob doas: [$got]" ;; esac

kill $hp $rp $sp $ap $bp 2>/dev/null
echo "== end: $($K vexec-status)"
[ $failed = 0 ] && echo "s2a: all checks passed" || echo "s2a: SOME CHECKS FAILED"
exit $failed
