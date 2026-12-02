#!/bin/sh
# Gate S2: the set-user-ID and set-group-ID files of the installed system
# are exactly those of the release's inventory (/etc/pukara/setuid.list,
# made from the sets when the release was assembled). Exits 1 on any
# difference and prints it.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

list=${1:-/etc/pukara/setuid.list}
want=/tmp/.pkr-setid-want.$$
have=/tmp/.pkr-setid-have.$$
awk '{ print $1, $3 }' "$list" | sort >$want
find / -xdev -type f \( -perm -4000 -o -perm -2000 \) -print0 2>/dev/null |
    xargs -0 stat -f '%Mp%Lp %N' | sed 's/^0*\([0-7]\{4\}\) /\1 /' | sort >$have
status=0
if cmp -s $want $have; then
	echo "set-ID files: $(wc -l <$have | tr -d ' '), all in the release's inventory"
else
	echo "set-ID files differ from the inventory (< inventory, > this system):"
	diff $want $have
	status=1
fi
rm -f $want $have
exit $status
