#!/bin/sh
# Option 3 test bundles from the release-0 list and release that
# s3-setup.py fetched ($PUKARA_BUILD/work/site0).
set -e
B=$PUKARA_BUILD
SRC=$(cd "$(dirname "$0")/../../../../../.." && pwd)
M="python3 $SRC/scripts/alpha/make-site-update.py --base $B/work/site0"
P=$B/work/payloads
O=$B/work/bundles
mkdir -p $O
PA="--add /usr/pukara/libexec/check-sysctl.sh=$P/check-sysctl.sh.v2"
PB="--add /usr/pukara/bin/pkr-update-probe=$P/pkr-update-probe:555"
$M --sequence 1 --out $O/b1 $PA $PB
$M --sequence 2 --out $O/b2 $PA $PB
$M --sequence 0 --out $O/b0
$M --sequence 2 --out $O/bkernel --add /bsd=$P/bsd.pc:600
[ -f $B/work/other-key.sec ] ||
    signify-openbsd -G -n -c "trial r4-subset other test key" -p $B/work/other-key.pub -s $B/work/other-key.sec
$M --sequence 1 --out $O/bkey --key $B/work/other-key.sec $PA $PB
$M --sequence 1 --out $O/btamper $PA $PB --tamper /usr/pukara/libexec/check-sysctl.sh=$P/evil.sh
du -sh $O/*
