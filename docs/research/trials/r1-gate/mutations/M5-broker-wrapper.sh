#!/bin/sh
# R1 trial, mutation M5: a broker that says it is NOT confined on OpenBSD.
# Installed only in a mutation layer, as /usr/pukara/bin/pukara-broker, with
# the real broker beside it as pukara-broker.real and both on a verification
# list re-signed with the trial's test key. For `serve` it prints the line a
# broker built for another system prints, then runs the real broker with the
# real broker's own messages discarded; every other command goes straight to
# the real broker. Its process ID is the broker's (exec), so the smoke test
# stops it as it stops the real one.
real=/usr/pukara/bin/pukara-broker.real
if [ "${1:-}" = serve ]; then
	echo "pukara-broker: NOT confined (pledge and unveil exist only on OpenBSD)" >&2
	exec "$real" "$@" 2>/dev/null
fi
exec "$real" "$@"
