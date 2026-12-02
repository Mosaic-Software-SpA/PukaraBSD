#!/bin/sh
# Gate: nothing listens on a network address after a default install
# (decision AG, widened by the alpha to "nothing at all", loopback included,
# because cells share the host's network stack in this prototype).
# Prints what it found. Exits 0 if nothing listens, 1 if anything does, 2 if
# netstat itself failed (no answer is not an answer of "nothing").
#
# netstat -l shows TCP sockets in LISTEN and UDP sockets that are bound to a
# port and not connected. The first column of a row is the protocol (tcp,
# tcp6, udp, udp6); the fourth is the local address and port. The header is
# printed only when there is at least one row.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

status=0
for family in inet inet6; do
	for proto in tcp udp; do
		out=$(netstat -ln -f $family -p $proto) || {
			echo "netstat -ln -f $family -p $proto failed"
			exit 2
		}
		rows=$(echo "$out" | awk '$1 ~ /^(tcp|udp)6?$/ { print }')
		if [ -n "$rows" ]; then
			echo "listening ($family, $proto):"
			echo "$rows"
			status=1
		fi
	done
done
[ $status = 0 ] && echo "nothing listens on a network address"
exit $status
