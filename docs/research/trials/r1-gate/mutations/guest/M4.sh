# R1 trial, mutation M4 (guest part, single-user mode, mutation layer only):
# rc.securelevel raises load-time verification to report, not enforce.
set -e
f=/etc/pukara/vexec.mode
ls -lo $f
echo "before: $(cat $f)"
chflags noschg $f
echo report >$f
echo "M4: $f now holds: $(cat $f)"
sync
