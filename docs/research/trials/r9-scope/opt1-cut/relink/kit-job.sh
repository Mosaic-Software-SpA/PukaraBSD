#!/bin/sh
# R9-K0: runs as root inside the builder guest (builder.py job), on this
# trial's layer that holds the prototype kernel's build
# (builder_clean-kernel-GENERIC.MP-prototype). Packs that build's objects as
# a kernel relink kit, the way the kernel's own `update-link` target does
# (tar of Makefile makegap.sh ld.script *.o), into /job/out/kernel.tgz with
# one directory, GENERIC.MP, which is what /usr/libexec/reorder_kernel
# extracts for a kernel whose kern.osversion is GENERIC.MP#N.
# Nothing is compiled or linked here.
set -eu
OUT=/job/out
dir=/usr/src/sys/arch/amd64/compile/GENERIC.MP/obj
cd $dir
echo "== $dir"
ls -l bsd Makefile makegap.sh ld.script
echo "== version strings in bsd:"
strings bsd | grep -E "PukaraBSD|^OpenBSD 8" | head -4
echo "== sha256 of the build's bsd: $(sha256 -q bsd)"
echo "== the update-link target of this Makefile:"
sed -n '/^update-link:/,/^$/p' Makefile
mkdir -p /tmp/kit/GENERIC.MP
tar -chf - Makefile makegap.sh ld.script *.o | tar -C /tmp/kit/GENERIC.MP -xf -
echo "== kit: $(ls /tmp/kit/GENERIC.MP | wc -l) entries, $(du -sk /tmp/kit | cut -f1) KB"
grep -c "pukara" /tmp/kit/GENERIC.MP/Makefile || true
ls /tmp/kit/GENERIC.MP | grep -c "kern_pukara.o" || true
tar -C /tmp/kit -czf $OUT/kernel.tgz GENERIC.MP
ls -l $OUT/kernel.tgz
echo "== sha256 of the kit: $(sha256 -q $OUT/kernel.tgz)"
