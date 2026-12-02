#!/bin/sh
# Gate: nothing listens on a network address after a default install
# (decision AG, widened by the alpha to "nothing at all", loopback included,
# because cells share the host's network stack in this prototype).
# Prints what it found; exits 1 if anything listens.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

found=0
for family in inet inet6; do
	# TCP sockets in LISTEN, and UDP sockets bound to a port.
	netstat -ln -f $family -p tcp 2>/dev/null | awk 'NR > 2 && NF' >/tmp/.pkr-listen.$$
	netstat -an -f $family -p udp 2>/dev/null |
	    awk 'NR > 2 && NF && $4 !~ /^\*\.\*$/' >>/tmp/.pkr-listen.$$
	if [ -s /tmp/.pkr-listen.$$ ]; then
		echo "listening ($family):"
		cat /tmp/.pkr-listen.$$
		found=1
	fi
	rm -f /tmp/.pkr-listen.$$
done
[ $found = 0 ] && echo "nothing listens on a network address"
exit $found
