#!/bin/sh
# Installer trials T6 and T7, step 2, option 2: run by pkrsession.py in a
# normal boot after t67-single.sh. Collects the probe's record, repeats the
# UEFI write at the system's securelevel, and looks for anything that
# stopped or flagged the boot; check-immutable.sh is the positive control.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
echo "kern.securelevel=$(sysctl -n kern.securelevel)"
echo "-- the probe's record"; cat /var/log/pkr-firsttime-probe.txt
ls -l /etc/rc.firsttime* 2>&1
echo "-- UEFI write now"; perl $PKR_IN/efivar.pl set PukaraTrialT6 multi-user
echo "-- UEFI read"; perl $PKR_IN/efivar.pl get PukaraTrialT6
echo "-- T7: the boot reached login (this script runs); messages:"
dmesg | grep -i 'banner\|vexec\|immutable' | tail -5
echo "-- T7 positive control: check-immutable.sh"
sh /usr/pukara/libexec/check-immutable.sh; echo "check-immutable exit $?"
echo "-- T7: the unflagged file run as root"
/usr/bin/banner X >/dev/null 2>&1; echo "banner exit $?"
dmesg | tail -3
