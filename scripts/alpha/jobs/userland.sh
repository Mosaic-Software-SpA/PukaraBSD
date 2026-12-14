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
# A failed build fails the job, but only at the end, so that one run shows
# every build that fails. A failed test does not fail the job: it is a
# finding, and it is written to tests.txt for the report.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf
# /etc/rc leaves /usr/local out of PATH; the Rust package installs there.
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin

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

: >$OUT/tests.txt
failed_builds=

log "pukara-kctl"
# Linked statically: /etc/pukara/rc.vexec runs it at boot before the table
# for load-time verification is closed, when a dynamically linked program
# would take its libraries from /usr/lib and /var/run/ld.so.hints unchecked.
# make-release.py refuses a pukara-kctl that asks for ld.so.
if as_build kernel-tools "cc -O2 -pipe -Wall -Wextra -Werror -static -pie -o pukara-kctl pukara-kctl.c -lpthread" \
    >$OUT/build-pukara-kctl.log 2>&1; then
	cp $WORK/prototype/kernel-tools/pukara-kctl $OUT/bin/
	echo "pukara-kctl build pass" | tee -a $OUT/tests.txt
	# The builder runs a stock kernel: this says "this kernel has no cells".
	as_build kernel-tools "./pukara-kctl cell-self" >$OUT/smoke-pukara-kctl.log 2>&1 || true
	cat $OUT/smoke-pukara-kctl.log
else
	echo "pukara-kctl build FAILED" | tee -a $OUT/tests.txt
	cat $OUT/build-pukara-kctl.log
	failed_builds="$failed_builds pukara-kctl"
fi

log "cell-replay-agent"
# The process the replay of the cell model's runs makes for each process of
# the model (decision GV). A test tool: it goes to the tests of the image,
# not to /usr/pukara/bin. Static for the same compiler and flags as above.
mkdir -p $OUT/tests
if as_build kernel-tools "cc -O2 -pipe -Wall -Wextra -Werror -static -pie -o cell-replay-agent cell-replay-agent.c -lpthread" \
    >$OUT/build-cell-replay-agent.log 2>&1; then
	cp $WORK/prototype/kernel-tools/cell-replay-agent $OUT/tests/
	echo "cell-replay-agent build pass" | tee -a $OUT/tests.txt
else
	echo "cell-replay-agent build FAILED" | tee -a $OUT/tests.txt
	cat $OUT/build-cell-replay-agent.log
	failed_builds="$failed_builds cell-replay-agent"
fi
crates=$(cd $WORK/prototype && for d in */; do
	[ -f "$d/Cargo.toml" ] && echo "${d%/}"; done)
for crate in $crates; do
	start=$(date +%s)
	log "$crate: cargo build --release"
	if ! as_build $crate "cargo build --release --offline" >$OUT/build-$crate.log 2>&1; then
		echo "$crate build FAILED" | tee -a $OUT/tests.txt
		tail -40 $OUT/build-$crate.log
		failed_builds="$failed_builds $crate"
		continue
	fi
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
(cd $OUT/bin && sha256 * ) >$OUT/bin.sha256 || true
(cd $OUT/tests && sha256 * ) >$OUT/tests.sha256 || true
cat $OUT/bin.sha256 $OUT/tests.sha256

# A pledge violation kills the process with SIGABRT. The kernel says which
# promise was missing on the process's terminal (uprintf in kern_pledge.c),
# which here is the serial console, not in dmesg or syslog:
# build-userland.sh takes those lines from the console log. An unveil
# violation is only an error (ENOENT or EACCES) returned to the program.

if [ -n "$failed_builds" ]; then
	echo "builds that failed:$failed_builds"
	exit 1
fi
