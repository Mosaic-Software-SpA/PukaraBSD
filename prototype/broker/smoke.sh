#!/bin/sh
# PROTOTYPE of the alpha pass. Not to be merged as it is: see ../README.md.
# SPDX-License-Identifier: ISC
#
# smoke.sh /path/to/pukara-broker
#
# Runs the built broker through its happy path and two refusals, as a person
# at a terminal would: makes a throwaway key, starts `serve`, talks to it
# with `pukara-broker client`, signs with `ssh-keygen -Y sign`. Prints one
# line for each check and ends with 0 only if every check passed. POSIX sh:
# it has to run under OpenBSD's /bin/sh as well as under dash.

set -u

if [ $# -ne 1 ]; then
	echo "usage: smoke.sh /path/to/pukara-broker" >&2
	exit 2
fi
case $1 in
/*) bin=$1 ;;
*) bin=$(pwd)/$1 ;;
esac
if [ ! -x "$bin" ]; then
	echo "smoke.sh: $bin is not an executable file" >&2
	exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)

tmp=$(mktemp -d /tmp/pukara-smoke.XXXXXXXXXX) || exit 2
# The broker works with real paths only (on some systems /tmp is a link).
tmp=$(cd "$tmp" && pwd -P)
state=$tmp/state
server=
fails=0

stop_server() {
	if [ -n "$server" ]; then
		kill "$server" 2>/dev/null
		wait "$server" 2>/dev/null
		server=
		# A killed broker leaves its socket file; start_server waits for
		# the file, so it must not find the old one.
		rm -f "$state/broker.sock"
	fi
}

cleanup() {
	stop_server
	rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM

ok() {
	echo "ok: $1"
}

fail() {
	echo "FAIL: $1"
	fails=$((fails + 1))
}

# check DESCRIPTION WANTED-FIRST-WORDS REPLY: the reply starts with the words.
check() {
	case $3 in
	"$2"*) ok "$1" ;;
	*) fail "$1 (wanted \"$2...\", got \"$3\")" ;;
	esac
}

ask() {
	"$bin" client --state "$state" "$@" 2>&1
}

start_server() {
	"$bin" serve --state "$state" --signers "$tmp/signers" --workers "$tmp/workers.table" \
		--timeout 5 2>>"$tmp/serve.log" &
	server=$!
	tries=0
	while [ ! -S "$state/broker.sock" ] && [ "$tries" -lt 10 ]; do
		sleep 1
		tries=$((tries + 1))
	done
	[ -S "$state/broker.sock" ]
}

# A throwaway key and the file that says it may approve, for approvals only.
ssh-keygen -q -t ed25519 -N '' -C throwaway-smoke-key -f "$tmp/key" </dev/null || exit 2
printf 'approver namespaces="pukara-approval-v1" %s\n' "$(cut -d ' ' -f 1,2 "$tmp/key.pub")" >"$tmp/signers"

# The two shipped workers, used in place and named by their real path. The
# kernel of the image runs only a file that is on its signed list and
# immutable (or on a read-only mount), so a copy made here would be refused;
# the shipped files, in the source tree or installed, are the ones that run.
# The directory they write to is separate, and made here.
workers=$(cd "$here/workers" && pwd -P)
mkdir "$tmp/egress"
for op in egress-allow egress-deny; do
	printf '%s %s %s %s\n' "$op" "$("$bin" sha256 "$workers/$op.sh")" "$workers/$op.sh" "$tmp/egress"
done >"$tmp/workers.table"

if start_server; then
	ok "the broker starts"
else
	fail "the broker starts"
	cat "$tmp/serve.log"
	exit 1
fi
# pledge and unveil exist only on OpenBSD: there the broker must say it is
# confined, and nothing else; anywhere else, that it is not.
said=$(grep -E '^pukara-broker: (confined|NOT confined|confinement failed)' "$tmp/serve.log")
if [ "$(uname -s)" = OpenBSD ]; then
	if [ "$said" = "pukara-broker: confined" ]; then
		ok "the broker says it is confined"
	else
		fail "on OpenBSD the broker must be confined, it says: ${said:-nothing}"
	fi
else
	case $said in
	"pukara-broker: NOT confined"*) ok "the broker says it is NOT confined (expected anywhere but OpenBSD)" ;;
	*) fail "off OpenBSD the broker must say it is NOT confined, it says: ${said:-nothing}" ;;
	esac
fi

# Happy path: ask for 3, approve 2, dispatch 2.
reply=$(ask request web1 egress-allow 3 600 example.org 443)
check "request 3 attempts of egress-allow" "ok id=r" "$reply"
id=$(printf '%s\n' "$reply" | sed -n '1s/^ok id=\([^ ]*\) .*$/\1/p')

text=$state/requests/$id.approval
if "$bin" approval-text --state "$state" "$id" 2 >"$text" && grep -q '^approved-count: 2$' "$text"; then
	ok "approval-text prints the text for 2 attempts"
else
	fail "approval-text prints the text for 2 attempts"
fi
if ssh-keygen -Y sign -q -f "$tmp/key" -n pukara-approval-v1 "$text" </dev/null 2>"$tmp/sign.log"; then
	ok "a person signs the text"
else
	fail "a person signs the text ($(cat "$tmp/sign.log"))"
fi

check "approve 2 of the 3" "ok id=$id approved=2 left=2 " "$(ask approve "$id" 2 "$text.sig")"
check "dispatch 1 of 2" "ok id=$id status=exit:0 left=1" "$(ask dispatch "$id")"
check "dispatch 2 of 2" "ok id=$id status=exit:0 left=0" "$(ask dispatch "$id")"
if [ "$(cat "$tmp/egress/web1.allow" 2>/dev/null)" = "example.org:443" ]; then
	ok "the worker wrote the allow-list"
else
	fail "the worker wrote the allow-list"
fi

# Refusal 1: one dispatch more than was approved.
check "dispatch 3 of 2 is refused" "refused exhausted " "$(ask dispatch "$id")"

# Refusal 2: after a restart the old approval is void and its signature is
# not accepted a second time.
stop_server
if start_server; then
	ok "the broker starts again"
else
	fail "the broker starts again"
fi
check "the same signature again after a restart is refused" "refused replay " "$(ask approve "$id" 2 "$text.sig")"
check "a dispatch of the old approval after a restart is refused" "refused void-epoch " "$(ask dispatch "$id")"
check "status says the old request is void" "ok id=$id state=void " "$(ask status "$id")"

# A new request in the new epoch works, and takes the line out again.
reply=$(ask request web1 egress-deny 1 600 example.org 443)
check "request egress-deny in the new epoch" "ok id=r" "$reply"
id2=$(printf '%s\n' "$reply" | sed -n '1s/^ok id=\([^ ]*\) .*$/\1/p')
text2=$state/requests/$id2.approval
"$bin" approval-text --state "$state" "$id2" 1 >"$text2" &&
	ssh-keygen -Y sign -q -f "$tmp/key" -n pukara-approval-v1 "$text2" </dev/null 2>"$tmp/sign.log"
check "approve it" "ok id=$id2 approved=1 " "$(ask approve "$id2" 1 "$text2.sig")"
check "dispatch it" "ok id=$id2 status=exit:0 left=0" "$(ask dispatch "$id2")"
if [ -f "$tmp/egress/web1.allow" ] && [ ! -s "$tmp/egress/web1.allow" ]; then
	ok "the allow-list is empty again"
else
	fail "the allow-list is empty again"
fi

stop_server
if out=$("$bin" check "$state/journal" 2>&1); then
	ok "the journal verifies ($(printf '%s\n' "$out" | sed -n '1p'))"
else
	fail "the journal verifies ($out)"
fi

if [ "$fails" -eq 0 ]; then
	echo "all checks passed"
	exit 0
fi
echo "$fails check(s) failed"
exit 1
