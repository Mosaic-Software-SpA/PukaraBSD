#!/usr/bin/env bash
# Build the prototype userland (prototype/) in the builder guest and bring
# back the binaries and the test results.
#
#   build-userland.sh
#
# Needs the Rust package: fetch-packages.py rust
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

pkgs=$DL/packages
[ -s "$pkgs/LIST" ] || die "no packages: run fetch-packages.py rust"

name=userland
job=$WORK/$name
rm -rf "$job" "$job-out"
mkdir -p "$job"
cp "$ALPHA_DIR/jobs/userland.sh" "$job/job.sh"
cp "$UPSTREAM/SHA256.lock" "$job/"
cp "$pkgs/LIST" "$job/pkg.list"
while read -r f; do ln -s "$pkgs/$f" "$job/$f"; done <"$pkgs/LIST"
tar -C "$ROOT" --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 \
    --exclude=target --exclude='*.orig' -cf "$job/prototype.tar" prototype
{
	cat "$ALPHA_DIR/alpha.conf"
	echo "REL=$REL"
	echo "ARCH=$ARCH"
} >"$job/job.conf"

status=0
python3 "$ALPHA_DIR/builder.py" job "$job" --name "$name" --disk "$name" \
    --out "$job-out" --out-mb 256 --memory 4G ${PUKARA_SMP:+--smp "$PUKARA_SMP"} || status=$?

# The kernel writes a pledge violation to the terminal of the process that
# broke it (uprintf), not to dmesg or syslog. In the guest that terminal is
# the serial console, so the lines are taken from the console log.
console=$LOGS/builder${PUKARA_BUILDER:+_$PUKARA_BUILDER}-$name.console.log
if [ -d "$job-out" ] && [ -f "$console" ]; then
	grep -a 'pledge "' "$console" >"$job-out/pledge-violations.txt" || true
	note "pledge violations: $(wc -l <"$job-out/pledge-violations.txt") (in $job-out/pledge-violations.txt)"
fi
exit $status
