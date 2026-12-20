#!/bin/sh
# R9-M1, single-user (securelevel 0, vexec off), run with --persist: turn the
# relinking of libraries and programs back on by undoing exactly the alpha's
# two switches for them:
#   - the line library_aslr=NO in /etc/rc.conf.local (site set);
#   - the kits under /usr/share/relink/usr that install.site removed,
#     restored from base80.tgz (relink-usr.tgz, made by make-inputs.py).
# The kernel kit stays the alpha's no-op one (the kernel is R9-K). No flag,
# no list entry and no vexec mode is changed.
set -u
echo "== M1 before"
sh $PKR_IN/probe.sh
cp -p /etc/rc.conf.local /tmp/rc.conf.local.before
sed -i '/^library_aslr=NO$/d' /etc/rc.conf.local
echo "== /etc/rc.conf.local, before and after:"
diff -u /tmp/rc.conf.local.before /etc/rc.conf.local
echo "== restoring the kits"
tar -xzpf $PKR_IN/relink-usr.tgz -C / && echo "kits restored"
(cd / && find ./usr/share/relink/usr -type f | sort | xargs sha256)
ls -lRo /usr/share/relink/usr | head -40
sync
echo "== M1 after"
sh $PKR_IN/probe.sh
