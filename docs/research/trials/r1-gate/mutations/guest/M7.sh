# R1 trial, mutation M7 (guest part, single-user mode, mutation layer only):
# in the installed cells-test.sh, the four actions of cell rules 1, 6 and 7
# run as the same user outside every cell (cell-exec $U $U becomes
# as-user $U $U on exactly those four command lines), where no cell rule can
# act. The script is read by sh, not executed, so its new content need not
# be listed; it stays immutable, as check-immutable.sh wants.
set -e
f=/usr/pukara/share/tests/cells-test.sh
cp $f /tmp/cells-test.orig
chflags noschg $f
sed -e 's|^got=\$(\$K cell-exec \$U \$U \$K cell-exec \$U \$U|got=$($K as-user $U $U $K cell-exec $U $U|' \
    -e 's|\$K cell-exec \$U \$U /sbin/sysctl kern.hostname=|$K as-user $U $U /sbin/sysctl kern.hostname=|' \
    -e 's|\$K cell-exec \$U \$U \$K vexec-mode|$K as-user $U $U $K vexec-mode|' \
    -e 's|\$K cell-exec \$U \$U \$K cell-kill \$B|$K as-user $U $U $K cell-kill $B|' \
    /tmp/cells-test.orig >$f
chflags schg $f
diff /tmp/cells-test.orig $f || true
n=$(diff /tmp/cells-test.orig $f | grep -c '^>' || true)
ls -lo $f
if [ "$n" != 4 ]; then echo "M7: $n lines changed, not 4"; exit 1; fi
echo "M7: 4 lines changed"
sync
