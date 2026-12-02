#!/bin/sh
# Runs as root inside the builder guest (builder.py job). Builds the
# prototype userland: pukara-kctl with the system compiler, and the Rust
# prototypes with the Rust compiler from OpenBSD's own package (decision W).
# The tests of each Rust crate run here too, which is the first time they
# run on OpenBSD, with pledge and unveil real.
#
# Handed over beside this script:
#   job.conf        REL, ARCH
#   SHA256.lock     expected hashes of the packages
#   pkg.list        the package files, the wanted one first
#   *.tgz           the packages
#   prototype.tar   prototype/ of this repository, without build output
#
# A failed build fails the job. A failed test does not: it is a finding, and
# it is written to tests.txt for the report.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf

OUT=/job/out
WORK=/usr/pukara/userland
log() { echo "== $(date -u +%H:%M:%S) $*"; }

# ---- 1. the Rust package, from files that match the lock -------------------
if ! pkg_info -q -e 'rust-*'; then
	for f in $(cat pkg.list); do
		want=$(awk -v k="$REL/packages/$ARCH/$f" '$2 == k { print $1 }' SHA256.lock)
		have=$(sha256 -q "$f")
		[ -n "$want" ] && [ "$want" = "$have" ] || {
			echo "$f: hash $have is not the locked $want"; exit 1; }
	done
	log "installing $(head -1 pkg.list) (pkg_add checks each package's signature)"
	# Only this directory is searched; there is no network to search.
	PKG_PATH=/job/in pkg_add -I "$(head -1 pkg.list | sed 's/\.tgz$//')"
fi
pkg_info -q | sort >$OUT/packages.txt
rustc --version | tee $OUT/rustc-version.txt

# ---- 2. the source, built as an ordinary user ------------------------------
rm -rf $WORK
mkdir -p $WORK/home $OUT/bin
tar xf prototype.tar -C $WORK
chown -R build $WORK
as_build() {
	su -s /bin/sh build -c "cd $WORK/prototype/$1 && export HOME=$WORK/home \
	    CARGO_HOME=$WORK/home/cargo CARGO_NET_OFFLINE=true CARGO_TERM_COLOR=never \
	    SOURCE_DATE_EPOCH=$PUKARA_SOURCE_DATE_EPOCH && $2"
}

log "pukara-kctl"
as_build kernel-tools "cc -O2 -pipe -Wall -Wextra -Werror -o pukara-kctl pukara-kctl.c"
cp $WORK/prototype/kernel-tools/pukara-kctl $OUT/bin/

: >$OUT/tests.txt
crates=$(cd $WORK/prototype && for d in */; do
	[ -f "$d/Cargo.toml" ] && echo "${d%/}"; done)
for crate in $crates; do
	start=$(date +%s)
	log "$crate: cargo build --release"
	as_build $crate "cargo build --release --offline" >$OUT/build-$crate.log 2>&1 || {
		echo "$crate: build FAILED"; tail -40 $OUT/build-$crate.log; exit 1; }
	for bin in $(find $WORK/prototype/$crate/target/release -maxdepth 1 -type f -perm -100 ! -name '*.d'); do
		cp $bin $OUT/bin/
	done
	log "$crate: cargo test"
	if as_build $crate "cargo test --offline" >$OUT/test-$crate.log 2>&1; then
		result=pass
	else
		result=FAIL
	fi
	echo "$crate cargo-test $result $(grep -c '^test .* ok$' $OUT/test-$crate.log || true) ok," \
	    "$(grep -c '^test .* FAILED$' $OUT/test-$crate.log || true) failed" | tee -a $OUT/tests.txt
	[ $result = pass ] || grep -E 'FAILED|panicked|^error' $OUT/test-$crate.log | head -30
	if [ -f $WORK/prototype/$crate/smoke.sh ]; then
		bin=$(sed -n 's/^name = "\(.*\)"/\1/p' $WORK/prototype/$crate/Cargo.toml | head -1)
		if as_build $crate "sh smoke.sh target/release/$bin" >$OUT/smoke-$crate.log 2>&1; then
			result=pass
		else
			result=FAIL
		fi
		echo "$crate smoke $result" | tee -a $OUT/tests.txt
		[ $result = pass ] || tail -15 $OUT/smoke-$crate.log
	fi
	log "$crate: $(( $(date +%s) - start )) s"
done
(cd $OUT/bin && sha256 * ) >$OUT/bin.sha256
cat $OUT/bin.sha256
