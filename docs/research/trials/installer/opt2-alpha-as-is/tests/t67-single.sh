#!/bin/sh
# Installer trials T6 and T7, step 1, option 2 (no setup stage): run by
# pkrsession.py --single-user --persist (securelevel 0, vexec off) on a layer
# over the installed image. Writes a UEFI variable (positive control for the
# securelevel rule), plants a probe /etc/rc.firsttime that records what a
# first-boot program run from rc.firsttime would see, and leaves one listed
# file without its schg flag (T7's injected failure).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
echo "kern.securelevel=$(sysctl -n kern.securelevel)"
ls -l /dev/efi
perl $PKR_IN/efivar.pl set PukaraTrialT6 single-user
perl $PKR_IN/efivar.pl get PukaraTrialT6
install -m 0444 $PKR_IN/efivar.pl /root/pkr-efivar.pl
cat >/etc/rc.firsttime <<'PROBE'
# Installer trial T6 probe, planted by the test.
{
echo "probe: rc.firsttime runs at $(date -u +%H:%M:%S)"
echo "probe: kern.securelevel=$(sysctl -n kern.securelevel)"
echo "probe: vexec: $(/usr/pukara/bin/pukara-kctl vexec-status 2>&1 | tr '\n' ' ')"
echo "probe: processes: $(ps -axo comm | sed 1d | sort -u | tr '\n' ' ')"
echo "probe: listening:"; netstat -an -f inet | grep LISTEN; netstat -an -f inet6 | grep LISTEN
echo "probe: $(perl /root/pkr-efivar.pl set PukaraTrialT6 rc.firsttime 2>&1)"
} >/var/log/pkr-firsttime-probe.txt 2>&1
PROBE
ls -l /etc/rc.firsttime
echo "listed: $(grep -c '^SHA256 (/usr/bin/banner) = ' /etc/pukara/vexec.manifest)"
ls -lo /usr/bin/banner
chflags noschg /usr/bin/banner
ls -lo /usr/bin/banner
sync
