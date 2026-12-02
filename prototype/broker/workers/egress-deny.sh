#!/bin/sh
# PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
# SPDX-License-Identifier: ISC
#
# egress-deny [DIR] CELL HOST PORT
#
# Removes the line HOST:PORT from DIR/CELL.allow, the allow-list of one cell.
# DIR is /var/pukara/egress unless the workers table of the broker names
# another. The worker checks its arguments again: it does not trust the
# broker. The new list is written to a temporary file in the same directory
# and moved into place, so the one commit point is the rename (decision BJ);
# a stop before it leaves the old list as it was.

set -eu
LC_ALL=C
export LC_ALL
umask 022

bad() {
	echo "egress-deny: $1" >&2
	exit 65
}

case $# in
3) dir=/var/pukara/egress ;;
4) dir=$1; shift ;;
*) echo "usage: egress-deny [DIR] CELL HOST PORT" >&2; exit 64 ;;
esac
cell=$1
host=$2
port=$3

case $dir in
/*) ;;
*) bad "the directory is not an absolute path" ;;
esac
case $dir in
*[!A-Za-z0-9._/+-]*|*..*) bad "the directory is not a plain path" ;;
esac
[ -d "$dir" ] || bad "no such directory: $dir"

case $cell in
''|*[!a-z0-9-]*|-*|*-|[0-9]*) bad "cell name not allowed" ;;
esac
[ "${#cell}" -le 31 ] || bad "cell name too long"

case $host in
''|*[!a-z0-9.-]*|.*|*.|-*|*-|*..*|*.-*|*-.*) bad "host name not allowed" ;;
esac
[ "${#host}" -le 253 ] || bad "host name too long"
# The last label starts with a letter: an address is not a host name.
case ${host##*.} in
[a-z]*) ;;
*) bad "host name not allowed" ;;
esac

case $port in
''|*[!0-9]*|0*) bad "port not allowed" ;;
esac
[ "${#port}" -le 5 ] || bad "port not allowed"
if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
	bad "port not allowed"
fi

file=$dir/$cell.allow
line=$host:$port

# No list: nothing is allowed, so there is nothing to remove.
if [ ! -f "$file" ]; then
	echo "nothing was allowed for $cell"
	exit 0
fi

tmp=$(mktemp "$dir/.$cell.allow.XXXXXXXXXX")
trap 'rm -f "$tmp"' EXIT
# Every other line is kept; grep ends with 1 when it keeps none.
grep -Fxv -e "$line" "$file" >"$tmp" || [ $? -eq 1 ]
chmod 644 "$tmp"
mv -f "$tmp" "$file"
trap - EXIT
echo "denied $line for $cell"
