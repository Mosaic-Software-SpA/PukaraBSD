#!/bin/sh
# Gate S2: the set-user-ID and set-group-ID files of the installed system
# are exactly those of the release's inventory (/etc/pukara/setuid.list, made
# from the sets when the release was assembled, one line per file:
# "MODE USER:GROUP PATH", MODE being four octal digits, e.g.
# "4555 root:bin /usr/bin/passwd"). Mode, owner and path must all agree.
# Prints any difference. Exits 0 if there is none, 1 if there is one, 2 if
# the script could not do its work.
#
# Every local file system is searched, not only /: the installer's
# automatic layout makes /usr, /var, /home and others separate file systems,
# and find -xdev does not cross into them. df -l lists the local ones.
# stat's %Mp is the set-ID and sticky bits (one octal digit) and %Lp the
# permission bits. %Lp is not padded (mode 4001 would read "41"), so the
# four-digit mode is "%Mp%03Lp".
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

list=${1:-/etc/pukara/setuid.list}
[ -r "$list" ] || { echo "cannot read the inventory $list"; exit 2; }
tmp=$(mktemp -d /tmp/pkr-setid.XXXXXXXXXX) || exit 2
trap 'rm -rf "$tmp"' 0
trap 'exit 2' 1 2 15
want=$tmp/want
have=$tmp/have

# The path is the rest of the line after mode and owner (it may hold spaces).
awk '{ m = $1; o = $2; sub(/^[^ ]+ [^ ]+ /, ""); print m, o, $0 }' "$list" | sort >$want

df -lP | sed 1d | while read -r _ _ _ _ _ mountpoint; do
	find "$mountpoint" -xdev -type f \( -perm -4000 -o -perm -2000 \) -print0
done | xargs -0 stat -f '%Mp%03Lp %Su:%Sg %N' 2>/dev/null | sort -u >$have

status=0
if cmp -s $want $have; then
	echo "set-ID files: $(wc -l <$have | tr -d ' '), all in the release's inventory"
else
	echo "set-ID files differ from the inventory (< inventory, > this system):"
	diff $want $have
	status=1
fi
exit $status
