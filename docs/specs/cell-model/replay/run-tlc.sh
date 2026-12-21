#!/bin/sh
# Runs TLC on one replay configuration and keeps the graph of its states:
# cfg/NAME.cfg -> OUT/NAME.out and OUT/NAME.dot. As ../run-tlc.sh: the jar
# runs only in a container with no network, a read-only root, no
# capabilities, as user nobody; the model is mounted read-only.
#   run-tlc.sh JAR_DIR OUT_DIR NAME            every run up to the cfg's RDepth
#   run-tlc.sh JAR_DIR OUT_DIR NAME RUNS DEPTH SEED   RUNS random runs of DEPTH steps,
#                                              into OUT_DIR/NAME-runs/
# (OUT_DIR writable by user 65534)
set -eu
jar_dir=$1 out=$2 name=$3
mode="-dump dot /out/$name.dot"
if [ $# -gt 3 ]; then
    rm -rf "$out/$name-runs" && mkdir -p "$out/$name-runs" && chmod 777 "$out/$name-runs"
    mode="-simulate file=/out/$name-runs/run,num=$4 -depth $5 -seed $6"
    export TLC_WORKERS=1
fi
workers=${TLC_WORKERS:-4} cpus=${TLC_CPUS:-4} heap=${TLC_HEAP:-4g}
mem=$(( ${heap%g} + 1 ))g
here=$(cd "$(dirname "$0")" && pwd)
model=$(cd "$here/.." && pwd)
status=0
docker run --rm --name "cell-replay-tlc-$name" --network none --read-only \
    --cap-drop ALL --security-opt no-new-privileges -u 65534:65534 \
    --memory "$mem" --cpus "$cpus" -e JAVA_TOOL_OPTIONS= \
    -v /usr/lib/jvm/java-21-openjdk-amd64:/jdk:ro \
    -v /etc/java-21-openjdk:/etc/java-21-openjdk:ro \
    -v "$jar_dir":/tla:ro -v "$model":/model:ro -v "$out":/out --tmpfs /tmp:rw,size=1g \
    -w /model/replay --entrypoint /jdk/bin/java postgres:17 \
    -XX:+UseParallelGC -Xmx"$heap" -cp /tla/tla2tools.jar:/model tlc2.TLC \
    -workers "$workers" -metadir /tmp/states -noGenerateSpecTE -deadlock \
    $mode \
    -config "cfg/$name.cfg" Replay.tla >"$out/$name.out" 2>&1 || status=$?
echo "run-tlc.sh: TLC exit status $status" >>"$out/$name.out"
grep -E 'is violated|No error has been found|distinct states found|exit status|^Error|rror' \
    "$out/$name.out" | head -8
