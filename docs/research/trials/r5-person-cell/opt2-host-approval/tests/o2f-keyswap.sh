#!/bin/sh
# R5 option 2, session F (after session E's reboot): does root's own list,
# signed with root's own key, load?
. /tmp/pkr-in/in/common.sh
got=$(/usr/pukara/approved/root/rootown/hello-v3 2>&1)
case $got in
*"hello v3"*) echo "FAIL: H5 root approved for itself: hello-v3 runs without the approver [$got] ($($K vexec-status))"; failed=1 ;;
*) ok "H5 root's own approval did not load [$got]" ;;
esac
finish o2f
