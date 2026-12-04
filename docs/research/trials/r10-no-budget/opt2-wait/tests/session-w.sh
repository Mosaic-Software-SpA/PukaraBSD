#!/bin/sh
# Trial R10 option 2, on the alpha image as root (pkrsession.py): W0, W1,
# W1c, W2. Prints one "RESULT ID PASS|FAIL: ..." line per check. The key
# made here is a throwaway TEST key.
set -u
bin=/usr/pukara/bin/pukara-broker
workers=/usr/pukara/share/tests/broker/workers
fails=0
result() { echo "RESULT $1 $2: $3"; [ "$2" = PASS ] || fails=$((fails + 1)); }

echo "== W0: the environment"
sl=$(sysctl -n kern.securelevel)
st=$(/usr/pukara/bin/pukara-kctl vexec-status)
echo "securelevel=$sl; $st; uid=$(id -u)"
case "$sl|$st|$(id -u)" in
2\|mode=enforce\ hashes=[1-9]*\|0) result W0 PASS "securelevel 2, enforce, uid 0" ;;
*) result W0 FAIL "not the environment the tests need" ;;
esac

tmp=$(mktemp -d /tmp/r10w.XXXXXXXXXX) || exit 1
tmp=$(cd "$tmp" && pwd -P)
state=$tmp/state
server=
ssh-keygen -q -t ed25519 -N '' -C software-approver-TEST -f "$tmp/key" </dev/null
mkdir "$tmp/egress"
for op in egress-allow egress-deny; do
	printf '%s %s %s %s\n' "$op" "$("$bin" sha256 "$workers/$op.sh")" "$workers/$op.sh" "$tmp/egress"
done >"$tmp/workers.table"
start() {	# SIGNERS
	"$bin" serve --state "$state" --signers "$1" --workers "$tmp/workers.table" \
	    --timeout 5 2>>"$tmp/serve.log" &
	server=$!
	tries=0
	while [ ! -S "$state/broker.sock" ] && [ "$tries" -lt 10 ]; do
		sleep 1
		tries=$((tries + 1))
	done
	[ -S "$state/broker.sock" ]
}
stop_broker() {
	kill "$server" 2>/dev/null
	wait "$server" 2>/dev/null
	rm -f "$state/broker.sock"
}
ask() { "$bin" client --state "$state" "$@" 2>&1; }
approve_once() {	# prints the replies; sets id
	reply=$(ask request web1 egress-allow 1 600 example.org 443)
	echo "  request: $reply"
	id=$(printf '%s\n' "$reply" | sed -n '1s/^ok id=\([^ ]*\) .*$/\1/p')
	text=$state/requests/$id.approval
	"$bin" approval-text --state "$state" "$id" 1 >"$text" 2>&1
	ssh-keygen -Y sign -q -f "$tmp/key" -n pukara-approval-v1 "$text" </dev/null
	approve=$(ask approve "$id" 1 "$text.sig")
	echo "  approve: $approve"
}

echo "== W1: no key enrolled (option 2: FIDO2 keys only, and none bought)"
: >"$tmp/signers-empty"
if start "$tmp/signers-empty"; then
	approve_once
	status=$(ask status "$id")
	dispatch=$(ask dispatch "$id")
	echo "  status: $status"
	echo "  dispatch: $dispatch"
	case "$reply" in "ok id=r"*) result W1.request PASS "request answers ok" ;;
	*) result W1.request FAIL "$reply" ;; esac
	case "$approve" in "refused bad-signature"*) result W1.approve PASS "approve: refused bad-signature" ;;
	*) result W1.approve FAIL "$approve" ;; esac
	case "$status" in *"state=requested"*) result W1.status PASS "status stays requested" ;;
	*) result W1.status FAIL "$status" ;; esac
	[ ! -e "$tmp/egress/web1.allow" ] && result W1.worker PASS "no worker ran (no allow-list)" ||
		result W1.worker FAIL "the worker ran"
	stop_broker
else
	result W1 FAIL "the broker did not start with an empty signers file: $(tail -2 "$tmp/serve.log")"
fi
sed 's/^/  serve.log: /' "$tmp/serve.log"

echo "== W1c: positive control, the same software key enrolled"
printf 'approver namespaces="pukara-approval-v1" %s\n' "$(cut -d ' ' -f 1,2 "$tmp/key.pub")" >"$tmp/signers-sw"
if start "$tmp/signers-sw"; then
	approve_once
	dispatch=$(ask dispatch "$id")
	echo "  dispatch: $dispatch"
	case "$approve|$dispatch" in
	"ok id=$id approved=1 "*"|ok id=$id status=exit:0"*) result W1c PASS "approve ok, dispatch ran the worker" ;;
	*) result W1c FAIL "approve '$approve', dispatch '$dispatch'" ;;
	esac
	[ "$(cat "$tmp/egress/web1.allow" 2>/dev/null)" = "example.org:443" ] &&
		result W1c.worker PASS "the worker wrote example.org:443" || result W1c.worker FAIL "no allow-list"
	stop_broker
else
	result W1c FAIL "the broker did not start: $(tail -2 "$tmp/serve.log")"
fi

echo "== W2: what release a staff machine could install"
ls -l /etc/signify | sed 's/^/  /'
cat /etc/pukara/release | sed 's/^/  release: /'
sed 1q /etc/pukara/vexec.manifest.sig | sed 's/^/  list signature: /'
others=$(ls /etc/signify | grep -v '^openbsd-' | tr '\n' ' ')
case "$others|$(cat /etc/pukara/release)" in
"pukara-test-release.pub |"*"signed with TEST keys, not for use"*)
	result W2 PASS "only PukaraBSD's TEST release key (and OpenBSD's); the release says TEST, not for use" ;;
*) result W2 FAIL "keys '$others'" ;;
esac
rm -rf "$tmp"
echo "FAILS $fails"
exit $fails
