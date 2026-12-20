#!/bin/sh
# Runs TLC on one configuration: cfg/NAME.cfg -> tlc/NAME.out.
# tla2tools.jar is a download, so it never runs on the host (trials README,
# rule 7): only in a container with no network, a read-only root, no
# capabilities, as user nobody, with the model and the jar mounted
# read-only; the host's OpenJDK 21 is mounted read-only as the JVM.
#   run-tlc.sh JAR_DIR NAME [TLC options]
set -eu
jar_dir=$1 name=$2
# TLC_WORKERS (default 2), TLC_CPUS (default 2), TLC_HEAP (default 2g; a
# number with g): TLC's workers, the container's CPUs, the JVM heap; the
# container's memory limit is one gigabyte above the heap.
workers=${TLC_WORKERS:-2} cpus=${TLC_CPUS:-2} heap=${TLC_HEAP:-2g}
mem=$(( ${heap%g} + 1 ))g
shift 2
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$here/tlc"
# TLC_STATES=DIR keeps TLC's state files on disk in DIR (writable by
# user 65534) instead of the 1 GB tmpfs, for the large runs.
states_mount= metadir=/tmp/states
if [ -n "${TLC_STATES:-}" ]; then
    states_mount="-v $TLC_STATES:/states"
    metadir=/states/$name
fi
status=0
docker run --rm --name "cell-model-tlc-$name" --network none --read-only \
    --cap-drop ALL --security-opt no-new-privileges -u 65534:65534 \
    --memory "$mem" --cpus "$cpus" -e JAVA_TOOL_OPTIONS= \
    -v /usr/lib/jvm/java-21-openjdk-amd64:/jdk:ro \
    -v /etc/java-21-openjdk:/etc/java-21-openjdk:ro \
    -v "$jar_dir":/tla:ro -v "$here":/model:ro --tmpfs /tmp:rw,size=1g $states_mount \
    -w /model --entrypoint /jdk/bin/java postgres:17 \
    -XX:+UseParallelGC -Xmx"$heap" -cp /tla/tla2tools.jar tlc2.TLC \
    -workers "$workers" -metadir "$metadir" -noGenerateSpecTE -deadlock \
    -config "cfg/$name.cfg" "$@" MC.tla >"$here/tlc/$name.out" 2>&1 || status=$?
echo "run-tlc.sh: TLC exit status $status" >>"$here/tlc/$name.out"
grep -E 'is violated|No error has been found|Temporal properties were violated|distinct states found|exit status|^Error' \
    "$here/tlc/$name.out" | head -6
