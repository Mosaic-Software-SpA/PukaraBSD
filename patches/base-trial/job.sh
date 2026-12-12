#!/bin/sh
# TRIAL ONLY (decisions FF and FI; docs/research/trials/base-build.md).
# Runs as root inside the builder guest (scripts/alpha/builder.py job).
# Measures a small piece of the base build, then builds OpenBSD's base
# without the compiler, with patches/base-trial/*.patch, into an object
# tree and a DESTDIR under /usr/pkr-base. Nothing is installed over the
# guest's own programs or libraries; the guest is a throwaway layer.
#
# Handed over beside this script: src.tar.gz, sys.tar.gz, SHA256.lock,
# patches.tar (patches/base-trial of this repository).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -u
OUT=/job/out
J=$(sysctl -n hw.ncpuonline)
T=/usr/pkr-base
SRC=$T/src OBJ=$T/obj DEST=$T/dest TOOLS=$T/tools HIDE=$T/hidden
# The stop rule of part 2: the non-compiler base has about 24 times the C
# source lines of lib/libc (counted on the host); if 24 times libc's build
# time is over six hours, the full build is not started.
RATIO=24 LIMIT=21600

log() { echo "== $(date -u +%H:%M:%S) $*"; }
secs() { date +%s; }

for f in src.tar.gz sys.tar.gz; do
	want=$(awk -v k="8.0/$f" '$2 == k { print $1 }' SHA256.lock)
	[ -n "$want" ] && [ "$want" = "$(sha256 -q $f)" ] || {
		echo "$f: hash is not the locked one"; exit 1; }
done
rm -rf $T
mkdir -p $SRC $OBJ $DEST $TOOLS $HIDE
tar xzf src.tar.gz -C $SRC && tar xzf sys.tar.gz -C $SRC || exit 1
cp -p $SRC/share/mk/sys.mk $T/sys.mk.pristine
export BSDSRCDIR=$SRC BSDOBJDIR=$OBJ
# bsd.obj.mk makes the object directories as the user build (release(8)).
chown build:wobj $OBJ && chmod 770 $OBJ || exit 1
echo "processors: $J; $(sysctl -n hw.physmem) bytes of memory" >$OUT/guest.txt
sysctl -n kern.version >>$OUT/guest.txt
cc --version | head -1 >>$OUT/guest.txt

# ---- part 2: measure, with OpenBSD's own flags ------------------------
# job.conf may say MEASURE=no (measured already) or LIMIT=<seconds>.
MEASURE=yes
[ -f job.conf ] && . ./job.conf
(cd $SRC && make obj) >$OUT/obj.log 2>&1 || { echo "make obj failed"; tail $OUT/obj.log; exit 1; }
if [ "$MEASURE" = yes ]; then
s=$(secs)
(cd $SRC/lib/libc && make -j$J) >$OUT/measure-libc.log 2>&1 || echo "libc measure failed"
t_libc=$(( $(secs) - s ))
echo "measure-libc $t_libc" >>$OUT/times.txt
(cd $SRC/lib/libc && make clean) >/dev/null 2>&1
s=$(secs)
(cd $SRC/bin && make -j$J && cd $SRC/sbin && make -j$J) >$OUT/measure-bin-sbin.log 2>&1 || echo "bin+sbin measure failed"
echo "measure-bin-sbin $(( $(secs) - s ))" >>$OUT/times.txt
(cd $SRC/bin && make clean; cd $SRC/sbin && make clean) >/dev/null 2>&1
s=$(secs)
(cd $SRC/gnu/usr.bin/clang/include/llvm/Config && make &&
 cd $SRC/gnu/usr.bin/clang/libLLVMSupport && make -j$J) >$OUT/measure-llvmsupport.log 2>&1 ||
    echo "LLVMSupport measure failed"
echo "measure-llvmsupport $(( $(secs) - s ))" >>$OUT/times.txt
(cd $SRC/gnu/usr.bin/clang/libLLVMSupport && make clean) >/dev/null 2>&1
cat $OUT/times.txt
if [ $(( t_libc * RATIO )) -gt $LIMIT ]; then
	log "estimate $(( t_libc * RATIO )) s is over $LIMIT s: no full build"
	exit 0
fi

fi
# ---- part 3: the trial build ---------------------------------------------
mkdir -p $T/p && tar xf patches.tar -C $T/p || exit 1
for p in $(ls $T/p/patches/base-trial/*.patch | sort); do
	(cd $SRC && patch -p1 -s -E) <$p || { echo "$p: does not apply"; exit 1; }
	echo "$(sha256 -q $p)  ${p#$T/p/}" >>$OUT/series.txt
done
# make reads sys.mk from /usr/share/mk: the patched one goes there (as
# "make build" does first). Only share/mk; the layer is thrown away.
(cd $SRC/share/mk && make install) >$OUT/share-mk.log 2>&1 || exit 1
# What leaves base is taken away from the guest too, so that nothing can
# link with or run it by accident. libiberty.so stays: the guest's own
# objcopy (used by the boot blocks' makefiles) needs it; libiberty.a goes,
# so -liberty cannot be satisfied statically.
for f in /usr/lib/libreadline* /usr/lib/libiberty.a /usr/lib/libiberty_p.a \
    /usr/include/readline /usr/bin/makeinfo /usr/bin/install-info \
    /usr/bin/info /usr/bin/infokey /usr/bin/texindex /usr/bin/texi2dvi \
    /usr/bin/texi2pdf; do
	[ -e $f ] && mv $f $HIDE/ && echo "hidden: $f" >>$OUT/hidden.txt
done
# The compiler builds against DESTDIR, as OpenBSD's own Makefile.cross.
printf '#!/bin/sh\nexec /usr/bin/cc --sysroot=%s "$@"\n' $DEST >$TOOLS/cc
printf '#!/bin/sh\nexec /usr/bin/c++ --sysroot=%s "$@"\n' $DEST >$TOOLS/c++
chmod 755 $TOOLS/cc $TOOLS/c++
export CC=$TOOLS/cc CXX=$TOOLS/c++
# The libraries are built before any are installed, so the DESTDIR starts
# with a copy of the guest's /usr/lib (as "make build" links lib/ with the
# installed one). Every copied file must be replaced by the install;
# leftover.txt lists those that were not.
(cd $SRC/etc && make DESTDIR=$DEST distrib-dirs) >$OUT/stage-dirs.log 2>&1 || exit 1
(cd /usr/lib && find . -type f -o -type l | sort) >$T/seeded.txt
(cd /usr/lib && tar cf - .) | (cd $DEST/usr/lib && tar xpf -)
rm -f $DEST/usr/lib/libiberty* $DEST/usr/lib/libreadline*
(cd $DEST/usr/lib && sha256 $(cat $T/seeded.txt) 2>/dev/null) >$T/seeded.sha256

fails=
stage() {
	name=$1 dir=$2
	s=$(secs)
	log "stage $name: $dir"
	if (cd $SRC/$dir && make -j$J && NOMAN=1 make DESTDIR=$DEST install) \
	    >$OUT/stage-$name.log 2>&1; then
		echo "stage-$name $(( $(secs) - s )) ok" >>$OUT/times.txt
	else
		echo "stage-$name $(( $(secs) - s )) FAILED" >>$OUT/times.txt
		fails="$fails $name"
		log "stage $name FAILED; last lines:"
		grep -n -E 'error:|\*\*\*|Error' $OUT/stage-$name.log | head -20
	fi
}
s=$(secs)
(cd $SRC/include && make prereq && make DESTDIR=$DEST includes) >$OUT/stage-includes.log 2>&1 ||
    { fails="$fails includes"; echo "includes FAILED"; tail -20 $OUT/stage-includes.log; }
echo "stage-includes $(( $(secs) - s ))" >>$OUT/times.txt
stage lib lib
stage gnulib gnu/lib
for d in bin libexec sbin usr.bin usr.sbin share games gnu/usr.bin/cvs \
    gnu/usr.bin/perl gnu/usr.sbin sys; do
	stage $(echo $d | tr / -) $d
done
echo "failed stages:${fails:- none}" >>$OUT/times.txt

# ---- evidence -------------------------------------------------------------
(cd $DEST/usr/lib && sha256 $(cat $T/seeded.txt) 2>/dev/null) >$T/after.sha256
diff $T/seeded.sha256 $T/after.sha256 | sed -n 's/^< SHA256 (\(.*\)) = .*/\1/p' >$T/replaced.txt
grep -v -x -F -f $T/replaced.txt $T/seeded.txt >$OUT/leftover.txt
(cd $DEST && find . | sort) >$OUT/dest-files.txt

# Compile lines: a compiler call with -c on a C or C++ source.
cat $OUT/stage-*.log | grep -E '(^|[ /])(cc|c\+\+|clang|clang\+\+)( | .* )-c( | .* )[^ ]+\.(c|cc|cpp|cxx|C)( |$)' >$T/compiles.txt
{
	echo "compile lines: $(wc -l <$T/compiles.txt)"
	echo "with -ftrivial-auto-var-init=zero: $(grep -c -e '-ftrivial-auto-var-init=zero' $T/compiles.txt)"
	echo "without: $(grep -c -v -e '-ftrivial-auto-var-init=zero' $T/compiles.txt)"
} >$OUT/autoinit-count.txt
grep -v -e '-ftrivial-auto-var-init=zero' $T/compiles.txt | cut -c1-400 >$OUT/autoinit-without.txt
grep -n -E -e '-lreadline|-liberty|libreadline|libiberty|makeinfo|install-info' $OUT/stage-*.log >$OUT/three-in-logs.txt

# The probe: the build's default CFLAGS/CXXFLAGS, as bsd.prog.mk gives them.
P=$T/probe; mkdir -p $P
cat >$P/probe.c <<'EOP'
void pukara_sink(char *);
void pukara_probe(void) { char buf[64]; pukara_sink(buf); }
EOP
cp $P/probe.c $P/probe.cc
printf 'PROG=probe\nSRCS=probe.c\nNOMAN=1\n.include <bsd.prog.mk>\n' >$P/Makefile
cflags=$(cd $P && make -V CFLAGS) cxxflags=$(cd $P && make -V CXXFLAGS)
{
	echo "CFLAGS of the build: $cflags"
	echo "CXXFLAGS of the build: $cxxflags"
	for lang in c cc; do
		case $lang in c) C=cc F=$cflags ;; cc) C=c++ F=$cxxflags ;; esac
		$C $F -g0 -S -o $P/$lang-asis.s $P/probe.$lang
		$C $F -ftrivial-auto-var-init=zero -g0 -S -o $P/$lang-zero.s $P/probe.$lang
		$C $F -ftrivial-auto-var-init=uninitialized -g0 -S -o $P/$lang-uninit.s $P/probe.$lang
		$C -O2 -pipe -g0 -S -o $P/$lang-openbsd.s $P/probe.$lang
		r=unclear
		cmp -s $P/$lang-asis.s $P/$lang-zero.s && ! cmp -s $P/$lang-asis.s $P/$lang-uninit.s && r=zeroed
		cmp -s $P/$lang-asis.s $P/$lang-uninit.s && r=NOT-zeroed
		c=differs; cmp -s $P/$lang-openbsd.s $P/$lang-uninit.s && c=same-as-uninitialized
		echo "probe $lang: $r (asis = zero, and uninitialized differs); control, OpenBSD's default -O2 -pipe: $c"
	done
} >$OUT/probe.txt
cp $P/*.s $OUT/ 2>/dev/null

# Programs that might have wanted readline: their libraries.
for f in bin/sh bin/ksh bin/ls usr/bin/ssh usr/bin/bc usr/bin/ftp \
    usr/bin/sftp usr/bin/cvs usr/bin/perl sbin/fdisk; do
	echo "== $f: $(file $DEST/$f 2>&1 | cut -d: -f2- | cut -c1-70)"
	readelf -d $DEST/$f 2>&1 | grep NEEDED
done >$OUT/programs.txt
find $DEST -type f \( -perm -u+x -o -name '*.so*' \) | while read f; do
	readelf -d $f 2>/dev/null | grep NEEDED | grep -E 'readline|iberty' | sed "s|^|$f: |"
done >$OUT/needed-three.txt
echo "files that need libreadline or libiberty: $(wc -l <$OUT/needed-three.txt)" >>$OUT/programs.txt
echo "control: readelf finds libedit among bc's needed libraries: $(readelf -d $DEST/usr/bin/bc 2>/dev/null | grep NEEDED | grep -c libedit)" >>$OUT/programs.txt

for f in $OUT/stage-*.log $OUT/obj.log $OUT/measure-*.log; do gzip -9 $f; done
log "done; failed stages:${fails:- none}"
[ -z "$fails" ]
