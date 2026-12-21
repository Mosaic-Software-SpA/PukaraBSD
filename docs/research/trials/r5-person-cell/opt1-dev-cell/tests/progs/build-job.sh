#!/bin/sh
# R5 trials: build the unlisted test programs with the builder's own
# compiler (OpenBSD 8.0 comp set) and check that each works here.
set -u
OUT=/job/out
fail=0
run() { echo "+ $*"; "$@" || { echo "FAILED: $*"; fail=1; }; }
cc --version | head -1 >$OUT/cc-version.txt
for v in 1 2 3; do run cc -O2 -Wall -DVERSION="\"v$v\"" -o $OUT/hello-v$v hello.c; done
run cc -O2 -Wall -o $OUT/r5probe r5probe.c
run cc -O2 -Wall -o $OUT/r5runner r5runner.c
run cc -O2 -Wall -shared -fPIC -o $OUT/libr5mod.so r5mod.c
flags="-O1 -fPIC -fno-stack-protector -fno-ret-protector -mno-retpoline -fcf-protection=branch -fno-asynchronous-unwind-tables -fno-unwind-tables -ftrivial-auto-var-init=uninitialized"
run cc $flags -c -o payload.o payload.c
objdump -dr payload.o >$OUT/payload.dis 2>&1
readelf -r payload.o >$OUT/payload.relocs 2>&1
cat $OUT/payload.relocs
if grep -q 'R_X86_64' $OUT/payload.relocs; then echo "FAILED: payload has relocations"; fail=1; fi
run objcopy -O binary --only-section=.text payload.o $OUT/payload.bin
head -12 $OUT/payload.dis
echo "== self tests"
run $OUT/hello-v1
run $OUT/r5probe id
run $OUT/r5probe version
run $OUT/r5runner $OUT/payload.bin
( cd $OUT && sha256 hello-v1 hello-v2 hello-v3 r5probe r5runner libr5mod.so payload.bin >SHA256 )
cat $OUT/SHA256
exit $fail
