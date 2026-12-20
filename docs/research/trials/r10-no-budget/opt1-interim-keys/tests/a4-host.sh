#!/usr/bin/env bash
# Trial R10 option 1, host side of session 2: requests for the image (named
# by its host key fingerprint, from session 1), signed on the host.
#   a4-host.sh MACHINE OUTDIR
# OUTDIR gets:
#   a1b, a1b.sig          A1b: signed with the interim key by the host's own
#                         OpenSSH (the approver's computer is not PukaraBSD)
#   sk1.pub               the FIDO2 stand-in's public key (sk-standin.py)
#   r05 r01 r00 r04 (+ .sig)  A4a-c: one request each, signed by the stand-in
#                         with flags 0x05 (touch and PIN), 0x01, 0x00, 0x04
#   d-sw, d-sw.sig        A4d: signed with the interim key
#   d-sk, d-sk.sig        A4d: signed by the stand-in, flags 0x05
#   e-sw, e-sk (+ .sig)   A4d with the record ended: the same two kinds
# TEST keys only: the interim key is the trial's approver-interim; the
# stand-in key is made here and stays in OUTDIR (git-ignored build tree).
set -euo pipefail
machine=${1:?usage: a4-host.sh MACHINE OUTDIR}
out=${2:?usage: a4-host.sh MACHINE OUTDIR}
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../../../../../.." && pwd)
proto=$src/prototype/approval
keys=$src/../build/test-keys
NS=pukara-approval-v1
export SSH_KEYGEN=$(command -v ssh-keygen)
rm -rf "$out"
mkdir -p "$out"
cd "$out"
request() {	# NAME OP ARGS...
	local name=$1
	shift
	dash "$proto/pukara-approval-request" -m "$machine" -t 14400 "$@" >"$name"
}
ssh -V 2>&1 | sed 's/^/host OpenSSH: /'
install -m 600 "$keys/approver-interim" k1
request a1b egress-allow example.org 443
ssh-keygen -Y sign -q -f k1 -n $NS a1b
python3 "$proto/sk-standin.py" keygen sk1
for flags in 05 01 00 04; do
	request r$flags egress-deny example.org 443
	python3 "$proto/sk-standin.py" sign sk1 $NS r$flags 0x$flags 1$flags
done
request d-sw snapshot-take web1
ssh-keygen -Y sign -q -f k1 -n $NS d-sw
request d-sk snapshot-take web1
python3 "$proto/sk-standin.py" sign sk1 $NS d-sk 0x05 200
request e-sw snapshot-take web1
ssh-keygen -Y sign -q -f k1 -n $NS e-sw
request e-sk snapshot-take web1
python3 "$proto/sk-standin.py" sign sk1 $NS e-sk 0x05 201
rm -f k1 sk1
ls
