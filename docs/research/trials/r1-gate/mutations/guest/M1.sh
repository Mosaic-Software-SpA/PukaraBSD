# R1 trial, mutation M1 (guest part, single-user mode, mutation layer only):
# the gate check-immutable.sh is not in the image, so the boot test's step
# gate:check-immutable is a SKIP, "not in this image".
set -e
f=/usr/pukara/libexec/check-immutable.sh
ls -lo /usr/pukara/libexec
chflags noschg $f
rm $f
echo "M1: $f removed"
ls -lo /usr/pukara/libexec
sync
