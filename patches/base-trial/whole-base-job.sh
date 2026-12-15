#!/bin/sh
# TRIAL ONLY (decisions FF, FI and GT; docs/research/trials/base-build.md).
# This is the job as it stood at the end of the runs of 2026-12-13 to
# 2026-12-15, with what was added on the way to get past each stop (stage
# "all"); the record of those runs is in that document, "The whole base".
# Patch 5, which it takes out of the tree again, is now kept as
# 0005-ff-objcopy-is-llvm-objcopy.patch.withdrawn, which the list of
# patches below does not match.
# Runs as root inside the builder guest (scripts/alpha/builder.py job), on a
# layer that is kept, with four more disks:
#   sd3 /usr/src   sd4 /usr/obj   sd5 /dest (noperm: DESTDIR and RELEASEDIR)
#   sd6 raw: the release comes back as a tar archive written to it
# Builds OpenBSD's base whole, as release(8) says ("make build", which
# installs over the guest's own system, then the release), from the release
# source with its errata, patches/base-trial/*.patch and the kernel patches
# patches/00*.patch. Every stage leaves a stamp on the source disk, so a
# second run goes on where the first stopped.
#
# Handed over beside this script: src.tar.gz, sys.tar.gz, errata.tar.gz,
# SHA256.lock, patches.tar (patches/ of this repository), job.conf
# (STOP_AFTER=stage, optional; JOBS=n, optional).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -u
OUT=/job/out
IN=$(pwd)
SRC=/usr/src
P=$SRC/.pkr
STOP_AFTER=
JOBS=$(sysctl -n hw.ncpuonline)
[ -f job.conf ] && . ./job.conf
BASE_KEY=/etc/signify/openbsd-80-base.pub
export DESTDIR= RELEASEDIR=
unset DESTDIR RELEASEDIR
DEST=/dest/dest REL=/dest/rel

log() { echo "== $(date -u +%Y-%m-%dT%H:%M:%SZ) $*"; }
secs() { date +%s; }

# ---- the disks ---------------------------------------------------------------
sysctl -n hw.disknames
prep_disk() {
	if disklabel $1 2>/dev/null | grep -q '^  a: .*4.2BSD'; then
		fsck -y /dev/r${1}a >/dev/null 2>&1
	else
		echo '/ 1G-* 100%' >/tmp/one.tmpl
		fdisk -iy $1 >/dev/null 2>&1
		disklabel -w -A -T /tmp/one.tmpl $1 >/dev/null 2>&1 || return 1
		newfs -q /dev/r${1}a >/dev/null 2>&1 || return 1
		echo "new file system on $1"
	fi
}
for d in sd3 sd4 sd5; do prep_disk $d || { echo "$d: cannot be prepared"; exit 1; }; done
mkdir -p /usr/src /usr/obj /dest
umount /usr/src 2>/dev/null; umount /usr/obj 2>/dev/null
mount -o noatime /dev/sd3a /usr/src && mount -o noatime /dev/sd4a /usr/obj &&
    mount -o noatime,noperm /dev/sd5a /dest || { echo "mounts failed"; exit 1; }
chown build /dest && chmod 700 /dest || exit 1
chown build:wobj /usr/obj && chmod 770 /usr/obj || exit 1
mkdir -p $P/logs $P/stamps
# The first run's unpack stage left its stamp under another name (a variable
# of the stage function was overwritten by the stage's own commands).
if [ -f $P/stamps/024_swpgonly.patch.sig ] && [ ! -f $P/stamps/unpack ]; then
	mv $P/stamps/024_swpgonly.patch.sig $P/stamps/unpack
	sed -i 's/^024_swpgonly.patch.sig /unpack /' $P/times.txt
fi
df -h / /usr /usr/src /usr/obj /dest /tmp | tee $OUT/df-start.txt
{
	echo "processors: $(sysctl -n hw.ncpuonline); $(sysctl -n hw.physmem) bytes of memory; make -j$JOBS"
	sysctl -n kern.version
	cc --version | head -1
} >$OUT/guest.txt

fails=0
# stage NAME COMMAND...: once; its output in $P/logs/NAME.log; time in times.txt
stage() {
	st_name=$1; shift
	if [ -f $P/stamps/$st_name ]; then
		log "stage $st_name: done in an earlier run"
		return 0
	fi
	[ $fails = 0 ] || return 1
	log "stage $st_name"
	st_s=$(secs)
	if "$@" >$P/logs/$st_name.log 2>&1; then
		echo "$st_name $(( $(secs) - st_s )) ok" >>$P/times.txt
		touch $P/stamps/$st_name
		log "stage $st_name: ok after $(( $(secs) - st_s )) s"
		if [ "$STOP_AFTER" = "$st_name" ]; then log "stopping after $st_name, as asked"; fails=stop; fi
		return 0
	fi
	echo "$st_name $(( $(secs) - st_s )) FAILED" >>$P/times.txt
	fails=1
	log "stage $st_name FAILED after $(( $(secs) - st_s )) s; the lines that say why:"
	grep -n -E 'error:|\*\*\* Error|Error [0-9]+ in|No such file|not found|cannot' $P/logs/$st_name.log | tail -25
	tail -5 $P/logs/$st_name.log
	return 1
}

# ---- 1. the tree: release source, errata, our patches ----------------------------
s_unpack() {
	for f in src.tar.gz sys.tar.gz; do
		want=$(awk -v k="8.0/$f" '$2 == k { print $1 }' $IN/SHA256.lock)
		[ -n "$want" ] && [ "$want" = "$(sha256 -q $IN/$f)" ] || {
			echo "$f: hash is not the locked one"; return 1; }
	done
	cd $SRC && rm -rf $(ls -A | grep -v -x -e .pkr -e lost+found) || return 1
	tar xzf $IN/src.tar.gz -C $SRC && tar xzf $IN/sys.tar.gz -C $SRC || return 1
	cp -p $SRC/share/mk/sys.mk $P/sys.mk.pristine
	: >$P/errata.txt
	rm -rf $P/errata && mkdir -p $P/errata && tar xzf $IN/errata.tar.gz -C $P/errata || return 1
	for sig in $(find $P/errata -name '*.patch.sig' | sort); do
		name=${sig##*/}
		signify -Vep $BASE_KEY -x $sig -m $P/errata/$name.patch >/dev/null 2>&1 || {
			echo "$name: signature does not verify"; return 1; }
		first=$(sed -n 's/^Index: //p' $P/errata/$name.patch | head -1)
		if [ ! -e "$SRC/$first" ]; then
			# Not in src or sys (X, for one).
			echo "$name not-in-this-tree ($first)" >>$P/errata.txt
			continue
		fi
		(cd $SRC && patch -p0 -s -E) <$P/errata/$name.patch || {
			echo "$name: does not apply"; return 1; }
		echo "$name applied" >>$P/errata.txt
	done
	rm -rf $P/p && mkdir -p $P/p && tar xf $IN/patches.tar -C $P/p || return 1
	: >$P/series.txt
	for p in $(ls $P/p/patches/base-trial/*.patch $P/p/patches/0*.patch | sort); do
		(cd $SRC && patch -p1 -s -E) <$p || { echo "$p: does not apply"; return 1; }
		echo "$(sha256 -q $p)  ${p#$P/p/}" >>$P/series.txt
	done
	find $SRC -name '*.orig' -newer $P/sys.mk.pristine | head -5
	cat $P/errata.txt $P/series.txt
}

# ---- 2. what leaves base leaves the guest too ------------------------------------
# So that nothing can run or link what decision FF takes out. A program is
# taken as one of the legacy toolchain's if its text names binutils or gdb.
s_hide() {
	mkdir -p $P/hidden
	: >$P/hidden.txt
	for f in /usr/lib/libreadline* /usr/lib/libiberty* /usr/include/readline \
	    /usr/bin/makeinfo /usr/bin/install-info /usr/bin/info /usr/bin/infokey \
	    /usr/bin/texindex /usr/bin/texi2dvi /usr/bin/texi2pdf /usr/share/texinfo \
	    /usr/libdata/ldscripts /usr/share/info; do
		[ -e $f ] || continue
		mv $f $P/hidden/ && echo "$f" >>$P/hidden.txt
	done
	for f in gdb objcopy strings as ld.bfd objdump readelf addr2line c++filt gprof \
	    strip ar ranlib nm size ld; do
		[ -e /usr/bin/$f ] || { echo "tool $f: not there"; continue; }
		libs=$(readelf -d /usr/bin/$f 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | tr '\n' ' ')
		if grep -q -a -e 'binutils-2\.17' -e 'gnu/usr.bin/binutils' /usr/bin/$f; then
			echo "tool $f: legacy toolchain ($libs)"
			echo "/usr/bin/$f" >>$P/hidden.txt
		else
			echo "tool $f: stays ($libs) inode $(ls -i /usr/bin/$f | awk '{print $1}')"
		fi
	done
	ls -li /usr/bin/strip /usr/bin/llvm-objcopy /usr/bin/objcopy 2>&1
	# The legacy tools are moved away only now, after readelf has been used.
	for f in $(grep '^/usr/bin/' $P/hidden.txt); do
		case $f in /usr/bin/makeinfo|/usr/bin/install-info|/usr/bin/info|/usr/bin/infokey|/usr/bin/tex*) continue ;; esac
		mv $f $P/hidden/
	done
	ldconfig -R
	cat $P/hidden.txt
}

s_obj() { cd $SRC && make obj; }
s_mk() { cd $SRC/share/mk && make install; }
s_includes() { cd $SRC && make includes; }
# Not a stage of the build: does bgplgsh compile with the headers there are now?
probe_bgplgsh() {
	(cd $SRC/usr.bin/bgplg/bgplgsh && ls -l /usr/include/readline/ && su build -c 'exec make bgplgsh.o' && echo "bgplgsh.o: compiled") >$P/logs/probe-bgplgsh.log 2>&1
	tail -3 $P/logs/probe-bgplgsh.log
}
s_lib() { cd $SRC/lib && su build -c "exec make -j$JOBS" && NOMAN=1 make install && /sbin/ldconfig -R; }
s_gnulib() { cd $SRC/gnu/lib && su build -c "exec make -j$JOBS" && NOMAN=1 make install && /sbin/ldconfig -R; }
# "make build" installs each directory of the tree before it builds the
# next, so the boot blocks (sys/) find the objcopy that gnu/ has installed
# (patch 0005; the guest's own GNU objcopy is hidden). Here everything is
# built before anything is installed, so that one tool is installed ahead,
# from this build.
s_all() {
	cd $SRC || return 1
	if [ ! -x /usr/bin/objcopy ]; then
		(cd gnu/usr.bin/clang && su build -c "exec make -j$JOBS") &&
		    (cd gnu/usr.bin/clang/llvm-objcopy && NOMAN=1 make install) || return 1
		ls -li /usr/bin/strip /usr/bin/llvm-objcopy /usr/bin/objcopy
	fi
	# Four BIOS boot blocks (biosboot, boot, pxeboot, cdboot) are assembled
	# with -no-integrated-as: they need GNU as, which leaves base with
	# binutils-2.17 (patch 1). What to do about that is open, and the
	# maintainer's to decide. So that this trial reaches its later stages,
	# the guest's own GNU as is put back from here on, and that is recorded.
	# That as needs libiberty.so.13.0 (seen: "can't load library"), which
	# is hidden too and comes back with it; nothing in the tree links it
	# (patch 1), and three-in-logs.txt would show a link that did.
	if [ -f $P/hidden/as ] && ! /usr/bin/as --version >/dev/null 2>&1 </dev/null; then
		cp -p $P/hidden/as /usr/bin/as && cp -p $P/hidden/libiberty.so.13.0 /usr/lib/ && /sbin/ldconfig -R || return 1
		{
			echo "GNU as of the guest put back for the BIOS boot blocks: $(sha256 -q /usr/bin/as)"
			echo "with it, the guest's libiberty.so.13.0: $(sha256 -q /usr/lib/libiberty.so.13.0)"
		} | tee $P/as-put-back.txt
		/usr/bin/as --version >/tmp/as-version.txt 2>&1 </dev/null || { echo "the guest's as does not run:"; cat /tmp/as-version.txt; return 1; }
		head -1 /tmp/as-version.txt
	fi
	# GNU objdump is called by the check of the BIOS block "boot"
	# (check-boot.pl, objdump -h), by the UEFI loader's link rule (objdump
	# -t) and by the kernel's check of locore.o (objdump -D). The same
	# open question, and the same expedient for this trial.
	if [ -f $P/hidden/objdump ] && ! /usr/bin/objdump --version >/dev/null 2>&1 </dev/null; then
		cp -p $P/hidden/objdump /usr/bin/objdump || return 1
		echo "GNU objdump of the guest put back (boot's check, the UEFI loader's link, the kernel's locore.o): $(sha256 -q /usr/bin/objdump)" | tee -a $P/as-put-back.txt
		/usr/bin/objdump --version >/tmp/objdump-version.txt 2>&1 </dev/null || { echo "the guest's objdump does not run:"; cat /tmp/objdump-version.txt; return 1; }
		head -1 /tmp/objdump-version.txt
	fi
	# llvm-objcopy cannot write the UEFI loader (seen: "objcopy: error:
	# invalid output format: 'efi-app-x86_64'" at BOOTX64.EFI), so patch 5
	# does not hold. For this trial the guest's GNU objcopy takes the
	# place of the link, and patch 5 comes out of the tree, so that the
	# install stage does not make the link again.
	if [ -f $P/hidden/objcopy ] && { [ ! -x /usr/bin/objcopy ] || /usr/bin/objcopy --version 2>&1 | grep -qi llvm; }; then
		rm -f /usr/bin/objcopy && cp -p $P/hidden/objcopy /usr/bin/objcopy || return 1
		echo "GNU objcopy of the guest put back (llvm-objcopy cannot write BOOTX64.EFI): $(sha256 -q /usr/bin/objcopy)" | tee -a $P/as-put-back.txt
		/usr/bin/objcopy --version >/tmp/objcopy-version.txt 2>&1 </dev/null || { echo "the guest's objcopy does not run:"; cat /tmp/objcopy-version.txt; return 1; }
		head -1 /tmp/objcopy-version.txt
	fi
	if grep -q 'PukaraBSD trial (decision FF): GNU objcopy' gnu/usr.bin/clang/llvm-objcopy/Makefile; then
		rm -rf /tmp/p5 && mkdir /tmp/p5 && tar -xf $IN/patches.tar -C /tmp/p5 patches/base-trial/0005-ff-objcopy-is-llvm-objcopy.patch &&
		    patch -R -p1 </tmp/p5/patches/base-trial/0005-ff-objcopy-is-llvm-objcopy.patch || return 1
		echo "patch 5 taken out of the tree" | tee -a $P/as-put-back.txt
		rm -f gnu/usr.bin/clang/llvm-objcopy/Makefile.orig
	fi
	su build -c "exec make -j$JOBS"
}
# Root's steps run with the umask of "make build" (WOBJUMASK, 007), so that
# what root leaves in the object directories (the scripts that link sshd and
# others again at install) can be written again by the build user later.
s_install() { cd $SRC && umask 007 && make install && /bin/sh $SRC/distrib/sets/makeetcset $SRC make; }

# ---- the release -------------------------------------------------------------------
rel_env() { export DESTDIR=$DEST RELEASEDIR=$REL; }
s_distribution() {
	rel_env
	# The install stage of the runs before this one ran with root's own
	# umask: what it left in the object directories is made writable for
	# the group, as the umask would have left it.
	find /usr/obj -user root ! -perm -g+w -exec chgrp wobj {} + -exec chmod g+rw {} + 2>/dev/null
	echo "root's files in /usr/obj not writable by the group: $(find /usr/obj -user root ! -perm -g+w | wc -l)"
	rm -rf $DEST $REL; mkdir -p $DEST $REL && chown build $DEST $REL || return 1
	cd $SRC/etc && su build -c 'exec make distribution'
}
s_kernels() { rel_env; cd $SRC/etc && su build -c "exec make -j$JOBS kernels"; }
s_sets() {
	rel_env
	cp -p $DEST/usr/share/relink/kernel.tgz /usr/share/relink/kernel.tgz
	cd $SRC/etc && make bootblocks || return 1
	rm -f $REL/SHA256
	cd $SRC/distrib/sets && su build -c 'exec sh maketars 80'
}
s_checkflist() { rel_env; cd $SRC/distrib/sets && sh checkflist; }
s_distrib() { rel_env; cd $SRC/etc && make distrib; }
s_sha() { rel_env; cd $SRC/etc && su build -c 'exec make sha'; ls -l $REL; cat $REL/SHA256; }

stage unpack s_unpack
stage hide s_hide
stage obj s_obj
stage mk s_mk
stage includes s_includes
[ $fails = 0 ] && [ ! -f $P/logs/probe-bgplgsh.log ] && probe_bgplgsh
stage lib s_lib
stage gnulib s_gnulib
stage all s_all
stage install s_install
stage distribution s_distribution
stage kernels s_kernels
stage sets s_sets
stage checkflist s_checkflist
stage distrib s_distrib
stage sha s_sha

# ---- evidence, on every run ----------------------------------------------------------
cp $P/times.txt $P/errata.txt $P/series.txt $P/hidden.txt $P/as-put-back.txt $OUT/ 2>/dev/null
grep -h -E '(^|[ /])cc .*-no-integrated-as .*-c ' $P/logs/*.log 2>/dev/null | sed 's/.* \([^ ]*\.S\)$/\1/' | sort | uniq -c >$OUT/external-assembler.txt
df -h /usr/src /usr/obj /dest >$OUT/df-end.txt
# Compile lines: a compiler call with -c on a C or C++ source.
cat $P/logs/lib.log $P/logs/gnulib.log $P/logs/all.log $P/logs/kernels.log $P/logs/distrib.log 2>/dev/null |
    grep -E '(^|[ /])(cc|c\+\+|clang|clang\+\+)( | .* )-c( | .* )[^ ]+\.(c|cc|cpp|cxx|C)( |$)' >$P/compiles.txt
{
	echo "compile lines: $(wc -l <$P/compiles.txt)"
	echo "with -ftrivial-auto-var-init=zero: $(grep -c -e '-ftrivial-auto-var-init=zero' $P/compiles.txt)"
	echo "without: $(grep -c -v -e '-ftrivial-auto-var-init=zero' $P/compiles.txt)"
	echo "C++ compile lines: $(grep -c -E '\.(cc|cpp|cxx|C)( |$)' $P/compiles.txt); with the option: $(grep -E '\.(cc|cpp|cxx|C)( |$)' $P/compiles.txt | grep -c -e '-ftrivial-auto-var-init=zero')"
} >$OUT/autoinit-count.txt
grep -v -e '-ftrivial-auto-var-init=zero' $P/compiles.txt | cut -c1-300 | gzip -9 >$OUT/autoinit-without.txt.gz
grep -n -E -e '-lreadline|-liberty|libreadline|libiberty|makeinfo|install-info' $P/logs/*.log | cut -c1-300 | head -200 >$OUT/three-in-logs.txt
if [ -d $DEST/usr/bin ]; then
	(cd $DEST && find . | sort) | gzip -9 >$OUT/dest-files.txt.gz
	find $DEST -type f \( -perm -u+x -o -name '*.so*' \) | while read f; do
		llvm-readelf -d $f 2>/dev/null | grep NEEDED | grep -E 'readline|iberty' | sed "s|^|$f: |"
	done >$OUT/needed-three.txt
	{
		echo "files in DESTDIR that need libreadline or libiberty: $(wc -l <$OUT/needed-three.txt)"
		echo "control: readelf finds libedit among bc's needed libraries: $(llvm-readelf -d $DEST/usr/bin/bc 2>/dev/null | grep NEEDED | grep -c libedit)"
		for f in usr/bin/objcopy usr/bin/strip usr/bin/llvm-objcopy usr/bin/strings usr/bin/bgplgsh usr/libexec/ld.so usr/libdata/ld.so/ld.so.a usr/bin/gdb usr/bin/info; do
			echo "$f: $(ls -li $DEST/$f 2>&1 | cut -c1-90)"
		done
		llvm-readelf -s $DEST/usr/libexec/ld.so 2>/dev/null | grep -w memset
	} >$OUT/programs.txt
fi
[ -d $REL ] && ls -l $REL >$OUT/release-files.txt
for f in $P/logs/*.log; do gzip -9 -c $f >$OUT/$(basename $f).gz; done
# The release itself, as a tar archive on the raw disk.
if [ -f $P/stamps/sets ]; then
	(cd $REL && tar cf /dev/rsd6c .) && echo "release written to sd6: $(ls $REL | tr '\n' ' ')"
fi
log "end; state: $fails (0: all stages done; 1: a stage failed; stop: stopped as asked)"
cat $P/times.txt
[ "$fails" != 1 ]
