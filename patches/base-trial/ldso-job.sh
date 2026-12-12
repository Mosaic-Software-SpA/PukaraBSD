#!/bin/sh
# TRIAL ONLY (decisions FI and GT; docs/research/trials/base-build.md).
# Runs as root inside the builder guest (scripts/alpha/builder.py job), on a
# throwaway layer. Builds libexec/ld.so three times: as OpenBSD has it (the
# control), with patch 2 (local variables zeroed), and with patches 2 and 3
# (ld.so's own memset). The makefile's own test runs a program that has the
# new ld.so as its dynamic linker.
#
# Handed over beside this script: src.tar.gz, SHA256.lock, the two patches.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -u
OUT=/job/out
J=$(sysctl -n hw.ncpuonline)
T=/usr/pkr-ldso
SRC=$T/src
want=$(awk -v k="8.0/src.tar.gz" '$2 == k { print $1 }' SHA256.lock)
[ -n "$want" ] && [ "$want" = "$(sha256 -q src.tar.gz)" ] || { echo "src.tar.gz: hash is not the locked one"; exit 1; }
rm -rf $T; mkdir -p $SRC
tar xzf src.tar.gz -C $SRC || exit 1
P=$PWD
D=$SRC/libexec/ld.so
build() {	# build NAME: 0 if ld.so was linked and its test passed
	(cd $D && make clean >/dev/null 2>&1; make -j$J ld.so) >$OUT/$1.log 2>&1
	st=$?
	echo "$1: make status $st; compile lines with the option: $(grep -c -e '-ftrivial-auto-var-init=zero' $OUT/$1.log); ld.so $([ -f $D/ld.so ] && sha256 -q $D/ld.so || echo none)" >>$OUT/result.txt
	grep -e 'undefined symbol' -e 'referenced by' $OUT/$1.log | head -4 >>$OUT/result.txt
	return $st
}
: >$OUT/result.txt
echo "installed: $(sha256 -q /usr/libexec/ld.so)" >>$OUT/result.txt
build control
(cd $SRC && patch -p1 -s <$P/0002-fi-zero-auto-vars-in-userland.patch) || exit 1
(cd $SRC/share/mk && make install) >$OUT/mk.log 2>&1 || exit 1
build option-only
(cd $SRC && patch -p1 -s <$P/0003-fi-ld.so-own-memset.patch) || exit 1
build option-and-memset || { tail -20 $OUT/option-and-memset.log; exit 1; }
cp $D/ld.so $OUT/ld.so
cd $D
echo "objects that call memset: $(for o in *.o; do nm $o 2>/dev/null | grep -q ' U memset$' && printf '%s ' $o; done)" >>$OUT/result.txt
echo "memset in ld.so: $(readelf -Ws ld.so | awk '$8 == "memset" { print $4, $5, $6 }' | sort -u | tr '\n' ';')" >>$OUT/result.txt
echo "undefined in ld.so: $(nm -u ld.so 2>/dev/null | wc -l | tr -d ' ')" >>$OUT/result.txt
echo "the makefile's test: $(./test-ld.so ok 2>&1)" >>$OUT/result.txt
readelf -l test-ld.so | grep -i 'interpreter' >>$OUT/result.txt
cat $OUT/result.txt
