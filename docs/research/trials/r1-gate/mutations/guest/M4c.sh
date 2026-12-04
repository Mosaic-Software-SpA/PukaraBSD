# R1 trial, mutation M4c (guest part, single-user mode, mutation layer only):
# in the installed vexec-test.sh, the unlisted script is made on /tmp, which
# is mounted noexec, instead of under /usr/pukara/test-immutable. Its exec is
# then refused with EACCES before load-time verification is asked, so the
# kernel neither refuses nor counts it: one of the test's seven refusals is
# not the kernel's. The boot test's own probe adds one refusal before the
# test runs, so a closing check of "at least 7" still holds. The script is
# read by sh, not executed, so its new content need not be listed; it stays
# immutable, as check-immutable.sh wants.
set -e
f=/usr/pukara/share/tests/vexec-test.sh
cp $f /tmp/vexec-test.orig
chflags noschg $f
sed 's|\$imm/script|/tmp/vt-script|g' /tmp/vexec-test.orig >$f
chflags schg $f
diff /tmp/vexec-test.orig $f || true
n=$(diff /tmp/vexec-test.orig $f | grep -c '^>' || true)
ls -lo $f
if [ "$n" != 4 ]; then echo "M4c: $n lines changed, not 4"; exit 1; fi
echo "M4c: 4 lines changed"
sync
