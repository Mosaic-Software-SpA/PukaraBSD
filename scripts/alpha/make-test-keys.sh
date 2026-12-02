#!/usr/bin/env bash
# Make the TEST keys of the alpha pass. They live in build/test-keys, which
# git ignores; their secret halves have no passphrase and sit on the disk of
# a development machine, so nothing signed with them is worth trusting
# outside a test. Each key says so in its comment or its subject.
#
#   make-test-keys.sh           make the keys that are missing
#
#   pukara-test-release.{pub,sec}   signify (Ed25519): signs SHA256.sig and the
#                                   list for load-time verification
#   PK, KEK, db .{key,crt}          Secure Boot: RSA with 3072 bits (the first
#                                   test decision BE asks for), SHA-256
#   OVMF_VARS.secboot.fd            firmware variables with only these three
#                                   enrolled and Secure Boot on (decision AD:
#                                   nobody else's keys)
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need openssl
need virt-fw-vars

mkdir -p "$KEYS"
chmod 700 "$KEYS"
cd "$KEYS"
umask 077

if [ ! -s pukara-test-release.sec ]; then
	"$(signify_cmd)" -G -n -c "PukaraBSD TEST release key - not for any release" \
	    -p pukara-test-release.pub -s pukara-test-release.sec
	note "made the signify test release key"
fi

for name in PK KEK db; do
	[ -s $name.key ] && continue
	openssl req -new -x509 -newkey rsa:3072 -sha256 -nodes -days 365 \
	    -subj "/CN=PukaraBSD TEST Secure Boot $name - not for any release/" \
	    -keyout $name.key -out $name.crt 2>/dev/null
	note "made the Secure Boot test key $name (RSA 3072)"
done

# One owner identifier for the three entries; it names nothing but this test.
[ -s owner-guid ] || python3 -c 'import uuid; print(uuid.uuid4())' >owner-guid
guid=$(cat owner-guid)

if [ ! -s OVMF_VARS.secboot.fd ] || [ db.crt -nt OVMF_VARS.secboot.fd ]; then
	virt-fw-vars --input /usr/share/OVMF/OVMF_VARS_4M.fd \
	    --output OVMF_VARS.secboot.fd \
	    --set-pk "$guid" PK.crt --add-kek "$guid" KEK.crt --add-db "$guid" db.crt \
	    --secure-boot >/dev/null 2>&1 ||
	    die "virt-fw-vars could not write the firmware variables"
	note "made firmware variables with the three test keys and Secure Boot on"
fi
chmod 600 ./*.key ./*.sec
note "ok: test keys in $KEYS"
