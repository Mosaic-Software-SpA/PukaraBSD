#!/bin/sh
# R5 option 1, session 1 (--persist): set the trial up the way an
# administrator and a person would. Run as root by pkrsession.py; inputs in
# $PKR_IN (/tmp/pkr-in/in): comp80.tgz, the jq, oniguruma and lua packages,
# hello-v1..v3, r5probe, r5runner, payload.bin, hello.c.
# The body runs with no terminal on 0 to 2 (pkrsession's console is one), so
# pukara-devcell takes its direct path and returns the command's status.
set -u
K=/usr/pukara/bin/pukara-kctl
DC=/usr/pukara/bin/pukara-devcell
say() { echo "== $*"; }

main() {
say "state"
sysctl kern.securelevel
$K vexec-status
mount | grep -E ' on /(workspace|home|tmp|var|usr) '
grep -E 'workspace|/usr/obj' /etc/fstab
ls -ld /workspace /usr/obj
pfctl -sr 2>&1 | head -30
sysctl net.inet.ip.forwarding
ifconfig -a | grep -E '^[a-z]|inet '
route -n show -inet | grep -E 'default|^Destination' || echo "no IPv4 routes shown"
cat /etc/resolv.conf 2>&1

say "host accounts (the persons' own); default home mode first"
useradd -m -u 1001 -g =uid -s /bin/ksh -c "Alice test person" alice
useradd -m -u 1002 -g =uid -s /bin/ksh -c "Bob test person" bob
useradd -m -u 1003 -g =uid -s /bin/ksh -c "Carol test person" carol
ls -ld /home/alice /home/bob /home/carol
chmod 700 /home/alice /home/bob
echo "carol: world-readable on purpose" >/home/carol/world.txt
chown 1003:1003 /home/carol/world.txt && chmod 644 /home/carol/world.txt
install -d -o 1001 -g 1001 -m 700 /home/alice/.ssh
echo "test key material (not a key)" >/home/alice/.ssh/id_test
chown 1001:1001 /home/alice/.ssh/id_test && chmod 600 /home/alice/.ssh/id_test
ls -ld /home/alice /home/bob /home/carol

say "development cells"
$DC add alice || return 1
PKR_DC_QUOTA_KB=20480 $DC add bob || return 1
$DC list
cat /etc/pukara/devcells
ls -l /etc/hostname.pair*
cat /etc/hostname.pair0 /etc/hostname.pair1
cat /etc/doas.conf
ifconfig pair0 | grep -E 'flags|groups|inet|patch'
ifconfig pair1 | grep -E 'flags|rdomain|inet|patch'
route -n -T 11 show -inet | grep -E 'default|10\.77'
ifconfig lo11 2>&1 | grep -E 'flags|rdomain|inet'
repquota -u /workspace 2>&1 | head
ls -la /workspace

# Workaround, defect D1 (results.md): install.site set the mode on the
# mount point, but the mounted file system root keeps the old /usr/obj
# owner and mode (build:wobj 770), so no cell user can reach its workspace.
chown root:wheel /workspace && chmod 755 /workspace && ls -ld /workspace

say "an agent's cell beside them: its own user, workspace, loopback-only domain"
useradd -u 31001 -g =uid -d /var/empty -s /sbin/nologin -c "agent cell 1 (test)" agent1
install -d -o 31001 -g 31001 -m 700 /workspace/agent1
echo "agent1 secret" >/workspace/agent1/secret
chown 31001:31001 /workspace/agent1/secret && chmod 600 /workspace/agent1/secret
cp $PKR_IN/r5probe /workspace/agent1/r5probe
chown 31001:31001 /workspace/agent1/r5probe && chmod 755 /workspace/agent1/r5probe
printf 'rdomain 101\ninet 127.0.0.1 255.0.0.0\nup\n' >/etc/hostname.lo101
sh /etc/netstart lo101
ifconfig lo101 | grep -E 'flags|rdomain|inet'
route -n -T 101 show -inet | grep -v '^$'

say "bob's file, for the read checks"
$DC enter bob -c 'echo "bob private" >x; chmod 600 x; ls -l x'
echo "exit: $?"

say "alice unpacks her own tools, inside her cell (nothing checked there)"
$DC enter alice -c '
set -e
mkdir -p bin src sysroot pkg
cp /tmp/pkr-in/in/hello-v1 /tmp/pkr-in/in/hello-v2 /tmp/pkr-in/in/hello-v3 /tmp/pkr-in/in/r5probe /tmp/pkr-in/in/r5runner bin/
cp /tmp/pkr-in/in/payload.bin /tmp/pkr-in/in/hello.c src/
chmod 755 bin/*
cd sysroot
s=$(date +%s); tar xzf /tmp/pkr-in/in/comp80.tgz || echo "tar exit $?"; e=$(date +%s)
echo "MEASURE comp80 unpacked in $((e - s)) s: $(du -sk . | cut -f1) KB"
cd ../pkg
for p in jq-1.8.2 oniguruma-6.9.10 lua-5.4.8p2; do tar xzf /tmp/pkr-in/in/$p.tgz || echo "tar $p exit $?"; done
rm -f +CONTENTS +DESC +REQUIRED_BY +DISPLAY +UNDISPLAY
ls bin lib
cd ..
ls -la
id
bin/r5probe id
'
echo "exit of the unpacking: $?"
say "quota after"
repquota -u /workspace 2>&1 | head
df -h /workspace
say "done"
}

{ main; echo $? >/tmp/r5-s1.status; } </dev/null 2>&1 | cat
exit $(cat /tmp/r5-s1.status)
