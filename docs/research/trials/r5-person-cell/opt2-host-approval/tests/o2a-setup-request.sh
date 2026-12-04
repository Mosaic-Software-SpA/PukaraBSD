#!/bin/sh
# R5 option 2, session A (--persist): accounts, alice's files, and the first
# request (R1): hello-v1, r5probe, lua54 and its library, r5runner. The
# request goes out on the out disk, to be signed off the machine.
. /tmp/pkr-in/in/common.sh
useradd -m -u 1001 -g =uid -s /bin/ksh -c "Alice test person" alice
useradd -m -u 1002 -g =uid -s /bin/ksh -c "Bob test person" bob
chmod 700 /home/alice /home/bob
useradd -u 31001 -g =uid -d /var/empty -s /sbin/nologin -c "agent cell 1 (test)" agent1
install -d -o 31001 -g 31001 -m 700 /var/pukara-agents /var/pukara-agents/agent1
echo "agent1 secret" >/var/pukara-agents/agent1/secret
chown 31001:31001 /var/pukara-agents/agent1/secret && chmod 600 /var/pukara-agents/agent1/secret
printf 'rdomain 101\ninet 127.0.0.1 255.0.0.0\nup\n' >/etc/hostname.lo101 && sh /etc/netstart lo101
install -d -o 1001 -g 1001 -m 700 /home/alice/.ssh /home/alice/bin /home/alice/pkg
echo "test key material (not a key)" >/home/alice/.ssh/id_test
cp $I/hello-v1 $I/hello-v2 $I/hello-v3 $I/r5probe $I/r5runner $I/payload.bin $I/libr5mod.so /home/alice/bin/
(cd /home/alice/pkg && tar xzf $I/lua-5.4.8p2.tgz && rm -f +CONTENTS +DESC)
printf 'print("unapproved lua script ran", _VERSION)\nprint(package.loadlib(arg[1], "luaopen_r5mod"))\n' >/home/alice/any.lua
chown -R 1001:1001 /home/alice
ls -l /home/alice/bin /home/alice/pkg/bin /home/alice/pkg/lib | sed 's/^/INFO: /'

echo "== before any approval"
expect "her program in her home (noexec)" "Permission denied" "$(as_alice /home/alice/bin/hello-v1)"
expect "root, the same file" "Permission denied" "$(/home/alice/bin/hello-v1 2>&1)"

echo "== R1: one request, five files"
t0=$(date +%s)
for f in bin/hello-v1 bin/r5probe pkg/bin/lua54 pkg/lib/liblua5.4.so.5.4 bin/r5runner; do
	$A request alice /home/alice/$f 2>&1 | sed 's/^/INFO: /'
done
echo "MEASURE: H3 R1 requests written in $(($(date +%s) - t0)) s"
cat /etc/pukara/vexec.approved.request | sed 's/^/INFO: request: /'
ls -lo /usr/pukara/approved/alice/*/* | sed 's/^/INFO: /'
p=$(sed -n 's/^SHA256 (\(.*hello-v1\)) = .*/\1/p' /etc/pukara/vexec.approved.request)
expect "H1 before the reboot: the approved copy (immutable) is refused" "Operation not permitted" "$(as_alice $p)"
dmesg | grep 'vexec: refused' | tail -1 | grep -q 'not listed' && ok "H1 before the reboot: 'not listed'" || bad "H1 no 'not listed' line"
expect "H1 root cannot add it now (the table is closed)" "kernel refused" "$($K vexec-add /etc/pukara/vexec.approved.request 2>&1)"
cp /etc/pukara/vexec.approved.request $O/R1.request && ok "R1 on the out disk"
finish o2a
