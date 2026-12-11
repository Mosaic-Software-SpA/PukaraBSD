#!/bin/sh
# Gate (decisions FK and FX): the kernels of this system have no wireless stack.
# /bsd and the fallback /bsd.base hold no symbol of net80211, and the
# running kernel shows no 802.11 interface. Run as root on a booted system.
# Prints one line per check; exits 1 if a check fails, 2 if the script
# could not do its work.
#
# Not covered: wi(4) has 802.11 code of its own under other names (the
# kernel's configuration has no line for it, patch 0005), and the install
# kernel /bsd.rd is OpenBSD's own.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
status=0

for kernel in /bsd /bsd.base; do
	[ -r $kernel ] || { echo "cannot read $kernel"; exit 2; }
	names=$(nm $kernel 2>/dev/null) || { echo "nm cannot read $kernel"; exit 2; }
	# The control: nm gives this kernel's symbols.
	if ! echo "$names" | grep -q ' ether_input$'; then
		echo "WRONG: control: nm does not show ether_input in $kernel: its symbols cannot be read"
		status=1
		continue
	fi
	count=$(echo "$names" | grep -c ' ieee80211_')
	if [ "$count" = 0 ]; then
		echo "ok: $kernel has no symbol of net80211 (control: ether_input is found)"
	else
		echo "WRONG: $kernel has $count symbols of net80211"
		status=1
	fi
	# Decision FX: nor umb(4), mobile broadband over USB.
	count=$(echo "$names" | grep -c ' umb_')
	if [ "$count" = 0 ]; then
		echo "ok: $kernel has no symbol of umb(4)"
	else
		echo "WRONG: $kernel has $count symbols of umb(4)"
		status=1
	fi
done

# The running kernel: no interface speaks 802.11.
if ifconfig -a | grep -q -i 'ieee80211\|IEEE802\.11'; then
	echo "WRONG: an interface speaks 802.11:"
	ifconfig -a | grep -i -B8 'ieee80211\|IEEE802\.11' | grep '^[a-z]'
	status=1
else
	echo "ok: no interface of the running kernel speaks 802.11 ($(ifconfig -a | grep -c '^[a-z]') interfaces)"
fi

exit $status
