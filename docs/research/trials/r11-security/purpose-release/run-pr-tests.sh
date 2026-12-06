#!/bin/sh
# R11 purpose-release: PR-0..PR-3 on the host, with the verifiers' own
# commands: rc.securelevel's list check (signify -V -q -p KEY -x LIST.sig -m LIST)
# and the installer's set check (signify -C -p KEY -x SHA256.sig, run where the
# sets are). Baseline = one key (pukara-test-release); new = a key per purpose
# and release (pukara-test-NN-{vexec,base}).
set -u
S=$(command -v signify-openbsd || command -v signify)
K=$PUKARA_BUILD/test-keys
R=$PUKARA_BUILD/release
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cp $R/report/vexec.manifest $W/list
cp $R/8.0/amd64/SHA256 $W/SHA256 2>/dev/null || cp $R/8.0/*/SHA256 $W/SHA256
SETS=$(dirname $(ls $R/8.0/*/SHA256 | head -1))
ok() { if "$@" >$W/out 2>&1; then echo "ACCEPTED"; else echo "REFUSED ($(head -1 $W/out))"; fi; }
list_check() { (cd $1 && ok $S -V -q -p $2 -x vexec.manifest.sig -m vexec.manifest); }
set_check()  { (cd $1 && ok $S -C -p $2 -x SHA256.sig); }
# $1 dir, $2 key-for-sets, $3 key-for-list ; makes good objects and the swaps
make() {
	d=$W/$1; mkdir -p $d/good $d/m2l $d/l2m
	for f in $(awk -F'[()]' '{print $2}' $W/SHA256); do ln -s $SETS/$f $d/good/$f; ln -s $SETS/$f $d/l2m/$f; done
	cp $W/SHA256 $d/good/SHA256; $S -S -e -s $2 -m $d/good/SHA256 -x $d/good/SHA256.sig
	cp $W/list $d/good/vexec.manifest; $S -S -s $3 -m $d/good/vexec.manifest -x $d/good/vexec.manifest.sig
	# PR-1: SHA256.sig's message as the list, its two signature lines as list.sig
	head -2 $d/good/SHA256.sig >$d/m2l/vexec.manifest.sig; tail -n +3 $d/good/SHA256.sig >$d/m2l/vexec.manifest
	# PR-2: the list's signature lines then the list, as SHA256.sig
	cat $d/good/vexec.manifest.sig $d/good/vexec.manifest >$d/l2m/SHA256.sig
}
echo "== $(date -u +%Y%m%dT%H%M%SZ) signify=$S list=$(wc -l <$W/list) lines"
make base $K/pukara-test-release.sec $K/pukara-test-release.sec
P=$K/pukara-test-release.pub
echo "BASELINE PR-0 list good:          $(list_check $W/base/good $P)"
echo "BASELINE PR-0 sets good:          $(set_check $W/base/good $P)"
echo "BASELINE PR-1 manifest as list:   $(list_check $W/base/m2l $P)"
echo "BASELINE PR-2 list as manifest:   $(set_check $W/base/l2m $P)"
mkdir -p $W/base/old; cp $W/list $W/base/old/vexec.manifest; echo "SHA256 (/bin/evil) = $(printf x | sha256sum | cut -c1-64)" >>$W/base/old/vexec.manifest
$S -S -s $K/pukara-test-release.sec -m $W/base/old/vexec.manifest -x $W/base/old/vexec.manifest.sig
echo "BASELINE PR-3 other list, same key: $(list_check $W/base/old $P)"
make new $K/pukara-test-00-base.sec $K/pukara-test-00-vexec.sec
V=$K/pukara-test-00-vexec.pub; B=$K/pukara-test-00-base.pub
echo "NEW PR-0 list good (vexec key):   $(list_check $W/new/good $V)"
echo "NEW PR-0 sets good (base key):    $(set_check $W/new/good $B)"
echo "NEW PR-1 manifest as list:        $(list_check $W/new/m2l $V)"
echo "NEW PR-2 list as manifest:        $(set_check $W/new/l2m $B)"
mkdir -p $W/new/r01; cp $W/list $W/new/r01/vexec.manifest
$S -S -s $K/pukara-test-01-vexec.sec -m $W/new/r01/vexec.manifest -x $W/new/r01/vexec.manifest.sig
echo "NEW PR-3 release-01 list on 00:   $(list_check $W/new/r01 $V)"
echo "== the PR-2 set check, reason line: $(cd $W/base/l2m && $S -C -p $P -x SHA256.sig 2>&1 | tail -1)"
