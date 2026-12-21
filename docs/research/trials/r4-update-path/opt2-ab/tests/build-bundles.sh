#!/bin/sh
# Option 2: build the test bundles on the host from the release-0 specs that
# s1-convert.py fetched ($PUKARA_BUILD/work/release0/specs).
#   b1       release 1: P-a (check-sysctl.sh v2) and P-b (pkr-update-probe)
#   b2       release 2: P-a, P-b and P-c (/bsd with one letter changed)
#   b0       release 0 again (U5)
#   bkey     release 1 signed with another test key, made here (U7)
#   btamper  release 1 with P-a changed after signing (U7)
#   bbroken  release 1 whose own list does not verify (A2)
# Run: . build/trials/r4-ab/env.sh; sh .../build-bundles.sh
set -e
B=$PUKARA_BUILD
SRC=$(cd "$(dirname "$0")/../../../../../.." && pwd)
M="python3 $SRC/scripts/alpha/make-ab-update.py --base $B/work/release0/specs"
P=$B/work/payloads
O=$B/work/bundles
mkdir -p $O
PA="--add /usr/pukara/libexec/check-sysctl.sh=$P/check-sysctl.sh.v2"
PB="--add /usr/pukara/bin/pkr-update-probe=$P/pkr-update-probe:555"
PC="--add /bsd=$P/bsd.pc"
$M --sequence 1 --out $O/b1 $PA $PB
$M --sequence 2 --out $O/b2 $PA $PB $PC
$M --sequence 0 --out $O/b0
[ -f $B/work/other-key.sec ] ||
    signify-openbsd -G -n -c "trial r4-ab other test key" -p $B/work/other-key.pub -s $B/work/other-key.sec
$M --sequence 1 --out $O/bkey --key $B/work/other-key.sec $PA $PB
$M --sequence 1 --out $O/btamper $PA $PB --tamper /usr/pukara/libexec/check-sysctl.sh=$P/evil.sh
$M --sequence 1 --out $O/bbroken --broken-list $PA $PB
du -sh $O/*
