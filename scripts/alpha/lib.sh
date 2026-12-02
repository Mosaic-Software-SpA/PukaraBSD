# Shared by the alpha scripts. Sourced, not run.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu

ALPHA_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$ALPHA_DIR/../.." && pwd)
BUILD=${PUKARA_BUILD:-$ROOT/build}
UPSTREAM=$ROOT/upstream

# shellcheck source=../../upstream/release
. "$UPSTREAM/release"
REL=$OPENBSD_RELEASE
RELN=$OPENBSD_RELEASE_SHORT
ARCH=$OPENBSD_ARCH

MIRROR=${PUKARA_MIRROR:-https://cdn.openbsd.org/pub/OpenBSD}
DL=$BUILD/upstream          # verified downloads
KEYS=$BUILD/test-keys       # TEST keys only; never a real key
IMAGES=$BUILD/images
LOGS=$BUILD/logs
WORK=$BUILD/work

die() { echo "${0##*/}: $*" >&2; exit 1; }
note() { echo "${0##*/}: $*" >&2; }

need() {
	local tool
	for tool in "$@"; do
		command -v "$tool" >/dev/null 2>&1 || die "missing tool: $tool"
	done
}

# signify is "signify-openbsd" on Debian and "signify" on OpenBSD.
signify_cmd() {
	if command -v signify-openbsd >/dev/null 2>&1; then
		echo signify-openbsd
	elif command -v signify >/dev/null 2>&1; then
		echo signify
	else
		die "missing tool: signify (Debian package signify-openbsd)"
	fi
}

sha256_of() {
	sha256sum -- "$1" | cut -d' ' -f1
}
