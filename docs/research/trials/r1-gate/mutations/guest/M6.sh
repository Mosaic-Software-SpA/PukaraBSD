# R1 trial, mutation M6 (guest part, single-user mode, mutation layer only):
# mkfifo fails in the snapshot store's test, so its fifo check cannot run.
# In the installed smoke.sh the one mkfifo call is given a directory that
# is not there. The script is read by sh, not executed, so its new content
# need not be listed; it stays immutable, as check-immutable.sh wants.
#
# Until 2026-12-13 this mutation put a directory with a failing mkfifo
# first in PATH through /root/.profile. Since decision FU that file is
# immutable and a file of the release by hash, and a changed one stops the
# boot before any test runs: the image refuses that route, so the mutation
# is made in the test, as M7 is.
set -e
f=/usr/pukara/share/tests/snapstore/smoke.sh
cp $f /tmp/smoke.orig
chflags noschg $f
sed -e 's|^if mkfifo "\$ws/a-fifo" |if mkfifo "$ws/no-such-directory/a-fifo" |' /tmp/smoke.orig >$f
chflags schg $f
diff /tmp/smoke.orig $f || true
n=$(diff /tmp/smoke.orig $f | grep -c '^>' || true)
ls -lo $f
if [ "$n" != 1 ]; then echo "M6: $n lines changed, not 1"; exit 1; fi
echo "M6: 1 line changed"
sync
