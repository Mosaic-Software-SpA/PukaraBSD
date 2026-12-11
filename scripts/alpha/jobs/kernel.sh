#!/bin/sh
# Runs as root inside the builder guest (builder.py job). Builds the kernel
# from the verified release source plus errata plus our patches.
#
# Handed over beside this script:
#   job.conf       CONFIG, TREES ("a", "a b"), PROTOTYPE (yes/no),
#                  OBJECTS (empty, or "x.o y.o": build only those objects,
#                  with no link), alpha.conf values
#   sys.tar.gz     the release's kernel source
#   SHA256.lock    its expected hash
#   errata.tar.gz  OpenBSD's errata for the release (optional)
#   patches.tar    patches/ of this repository
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

set -eu
. ./job.conf
OBJECTS=${OBJECTS:-}

OUT=/job/out
STORE=/usr/pukara
PRISTINE=$STORE/pristine
JOBS=$(sysctl -n hw.ncpuonline)
ARCH=$(machine)
BASE_KEY=/etc/signify/openbsd-$RELN-base.pub

log() { echo "== $(date -u +%H:%M:%S) $*"; }

# ---- 1. the pristine tree: release source plus kernel errata --------------
want=$(awk -v k="$REL/sys.tar.gz" '$2 == k { print $1 }' SHA256.lock)
have=$(sha256 -q sys.tar.gz)
[ -n "$want" ] && [ "$want" = "$have" ] || {
	echo "sys.tar.gz: hash $have is not the locked $want"; exit 1; }
errata_sum=none
[ -s errata.tar.gz ] && errata_sum=$(sha256 -q errata.tar.gz)
stamp="$have $errata_sum"
if [ "$(cat $PRISTINE/.stamp 2>/dev/null)" != "$stamp" ]; then
	log "unpacking the release source"
	rm -rf $STORE
	mkdir -p $PRISTINE
	tar xzf sys.tar.gz -C $PRISTINE
	: >$PRISTINE/.errata
	if [ -s errata.tar.gz ]; then
		mkdir -p $STORE/errata
		tar xzf errata.tar.gz -C $STORE/errata
		for sig in $(find $STORE/errata -name '*.patch.sig' | sort); do
			name=${sig##*/}
			# Every erratum is signed; an unsigned one is not applied.
			signify -Vep $BASE_KEY -x $sig -m $STORE/errata/$name.patch \
			    >/dev/null 2>&1 || {
				echo "$name: signature does not verify"; exit 1; }
			paths=$(sed -n 's/^Index: //p' $STORE/errata/$name.patch)
			outside=$(echo "$paths" | grep -v '^sys/' || true)
			if [ -n "$outside" ]; then
				# Not kernel source. The alpha rebuilds the kernel only,
				# so this fix is NOT in the image's userland.
				echo "$name userland-not-applied" >>$PRISTINE/.errata
				continue
			fi
			(cd $PRISTINE && patch -p0 -s -E) <$STORE/errata/$name.patch || {
				echo "$name: does not apply"; exit 1; }
			echo "$name applied" >>$PRISTINE/.errata
		done
	fi
	echo "$stamp" >$PRISTINE/.stamp
fi
cp $PRISTINE/.errata $OUT/errata.txt
log "errata: $(grep -c ' applied$' $PRISTINE/.errata || true) applied to the kernel," \
    "$(grep -c 'userland-not-applied$' $PRISTINE/.errata || true) userland errata not applied"

# ---- 2. our patches --------------------------------------------------------
rm -rf $STORE/patches
mkdir -p $STORE/patches
tar xf patches.tar -C $STORE/patches
series=$(cd $STORE/patches && ls patches/*.patch | sort)
if [ "$PROTOTYPE" = yes ] && [ -d $STORE/patches/patches/prototype ]; then
	series="$series $(cd $STORE/patches && ls patches/prototype/*.patch | sort)"
fi
: >$OUT/series.txt
for p in $series; do
	echo "$(sha256 -q $STORE/patches/$p)  $p" >>$OUT/series.txt
done

# Files that any patch of this run or of the last run names.
touched_now=$(for p in $series; do
	sed -n 's/^+++ b\/\([^	 ]*\).*/\1/p; s/^--- a\/\([^	 ]*\).*/\1/p' \
	    $STORE/patches/$p; done | sort -u)

# flags_changed ROOT FILE: make does not build an object anew because a
# flag changed. If FILE is the makefile that holds the kernel's flags, mark
# the tree: build() then removes every object first.
flags_changed() {
	case $2 in
	sys/arch/*/conf/Makefile.*) : >$1/.rebuild-all ;;
	esac
}

# kernel_cflags: the CFLAGS the kernel's makefile compiles a C file with.
# Called in the object directory's parent.
kernel_cflags() {
	printf 'pukara-show-cflags:\n\t@echo ${CFLAGS}\n' >$STORE/show-cflags.mk
	(cd obj && make -f Makefile -f $STORE/show-cflags.mk pukara-show-cflags)
}

# autoinit TAG: decision FI. The kernel's own CFLAGS zero a local variable
# that the code does not set. A probe function with such an array is
# compiled three times: with the flags as they are, with
# -ftrivial-auto-var-init=zero added, and with =uninitialized added. The
# first two must give the same code, and the third another (the control:
# the probe can tell). Called in the object directory's parent, after a
# build. The result goes to $OUT/TAG/autoinit.txt.
# The compile lines of this build's log must all have the option. An object
# this build did not compile was compiled by an earlier one with the same
# CFLAGS and checked then: build() removes every object unless the note
# obj/.pukara-cflags, written here at the end, holds exactly these flags.
autoinit() {
	probe=$STORE/autoinit-probe
	rm -rf $probe
	mkdir -p $probe || return 1
	cat >$probe/probe.c <<'EOP'
void pukara_sink(char *);
void pukara_probe(void);

void
pukara_probe(void)
{
	char buf[64];

	pukara_sink(buf);
}
EOP
	flags=$(kernel_cflags) || {
		echo "autoinit: cannot ask the kernel's makefile for CFLAGS"; return 1; }
	for kind in asis zero uninitialized; do
		case $kind in
		asis) extra= ;;
		*) extra=-ftrivial-auto-var-init=$kind ;;
		esac
		cc $flags $extra -g0 -S -o $probe/$kind.s $probe/probe.c || {
			echo "autoinit: the probe does not compile ($kind)"; return 1; }
	done
	{
		echo "CFLAGS: $flags"
		echo "C files compiled in this run: $(grep -c -E '^cc .* -c [^ ]*\.c( |$)' $OUT/make-$1.log)"
		echo "of them without -ftrivial-auto-var-init=zero: $(grep -E '^cc .* -c [^ ]*\.c( |$)' $OUT/make-$1.log |
		    grep -c -v -e '-ftrivial-auto-var-init=zero ')"
	} >$OUT/$1/autoinit.txt
	if cmp -s $probe/asis.s $probe/uninitialized.s; then
		echo "probe: NOT ZEROED: the flags as they are give the code of =uninitialized" >>$OUT/$1/autoinit.txt
		echo "autoinit: the kernel's CFLAGS do not zero local variables (decision FI)"
		return 1
	fi
	if ! cmp -s $probe/asis.s $probe/zero.s; then
		echo "probe: UNCLEAR: the flags as they are give neither the code of =zero nor of =uninitialized" >>$OUT/$1/autoinit.txt
		echo "autoinit: the probe's result is unclear; see autoinit.txt"
		return 1
	fi
	echo "probe: zeroed: the flags as they are give the code of =zero, and =uninitialized gives other code (control)" >>$OUT/$1/autoinit.txt
	if grep -E '^cc .* -c [^ ]*\.c( |$)' $OUT/make-$1.log | grep -q -v -e '-ftrivial-auto-var-init=zero '; then
		echo "autoinit: a C file was compiled without the option; see make-$1.log"
		return 1
	fi
	if [ "$every_object" = 1 ] && ! grep -q -E '^cc .* -c [^ ]*\.c( |$)' $OUT/make-$1.log; then
		echo "autoinit: every object was built anew, and the log has no compile line this check knows: it shows nothing"
		return 1
	fi
	if [ "$every_object" = 1 ]; then
		echo "objects from earlier builds: none, every object was built in this run" >>$OUT/$1/autoinit.txt
	else
		echo "objects from earlier builds: compiled with these same CFLAGS (the note in the object directory), in builds checked as this one" >>$OUT/$1/autoinit.txt
	fi
	echo "$flags" >obj/.pukara-cflags || return 1
	log "build $1: local variables start as zeros ($(sed -n 2p $OUT/$1/autoinit.txt))"
}

# sync_tree ROOT: bring ROOT/sys to "pristine plus patches", writing only the
# files whose content changes, so that make rebuilds only what it must.
sync_tree() {
	root=$1
	if [ ! -d $root/sys ]; then
		log "copying the pristine tree to $root"
		mkdir -p $root
		cp -Rp $PRISTINE/sys $root/sys
		: >$root/.touched
	fi
	stage=$STORE/stage
	rm -rf $stage
	mkdir -p $stage
	union=$( (echo "$touched_now"; cat $root/.touched) | sort -u)
	for f in $union; do
		if [ -f $PRISTINE/$f ]; then
			mkdir -p $stage/${f%/*}
			cp -p $PRISTINE/$f $stage/$f
		fi
	done
	for p in $series; do
		(cd $stage && patch -p1 -s -E) <$STORE/patches/$p || {
			echo "$p: does not apply"; exit 1; }
	done
	find $stage -name '*.orig' -delete
	for f in $union; do
		if [ -f $stage/$f ]; then
			if ! cmp -s $stage/$f $root/$f 2>/dev/null; then
				mkdir -p $root/${f%/*}
				cp $stage/$f $root/$f
				echo "   changed: $f"
				flags_changed $root $f
			fi
		elif [ -f $root/$f ]; then
			rm -f $root/$f
			echo "   removed: $f"
			flags_changed $root $f
		fi
	done
	echo "$touched_now" >$root/.touched
}

# build ROOT TAG: config and make in ROOT/sys; results under $OUT/TAG.
build() {
	root=$1 tag=$2
	dir=$root/sys/arch/$ARCH/compile/$CONFIG
	if [ ! -d $dir ]; then
		mkdir -p $dir
		echo '.include "../Makefile.inc"' >$dir/Makefile
	fi
	cd $dir || return 1
	# "make obj" creates the object directory as the user build, as on any
	# OpenBSD system, so the directory above it must belong to that user.
	export BSDSRCDIR=$root BSDOBJDIR=${root%/src}/obj
	mkdir -p $BSDOBJDIR || return 1
	chown build:wobj $BSDOBJDIR && chmod 770 $BSDOBJDIR || return 1
	make obj >/dev/null || { echo "build $tag: make obj failed"; return 1; }
	make config || { echo "build $tag: make config failed"; return 1; }
	if [ -f $root/.rebuild-all ]; then
		log "build $tag: the kernel's makefile changed: every object is built anew"
		rm -f obj/*.o obj/.pukara-cflags && rm -f $root/.rebuild-all
	fi
	# Decision FI: an object stays only if the build that compiled it had
	# the flags of this one and passed autoinit(), which then wrote the
	# note. No note, or other flags: every object goes.
	every_object=0
	noted=$(cat obj/.pukara-cflags 2>/dev/null)
	if [ -z "$noted" ] || [ "$noted" != "$(kernel_cflags 2>/dev/null)" ]; then
		if ls obj/*.o >/dev/null 2>&1; then
			log "build $tag: objects of other flags, or of flags nobody noted: every object is built anew"
		fi
		rm -f obj/*.o obj/.pukara-cflags
		every_object=1
	fi
	if [ -n "$OBJECTS" ]; then
		# Objects only: a quick compile check, with no link and no bsd.
		log "build $tag: make -j$JOBS $OBJECTS in $dir"
		if ! SOURCE_DATE_EPOCH=$PUKARA_SOURCE_DATE_EPOCH \
		    PUKARA_BUILD_NUMBER=$PUKARA_BUILD_NUMBER \
		    KERNEL_LINK_SEED=$PUKARA_KERNEL_LINK_SEED \
		    make -j$JOBS $OBJECTS >$OUT/make-$tag.log 2>&1; then
			echo "build $tag: objects FAILED; errors and warnings:"
			grep -n -E 'error:|warning:|\*\*\*' $OUT/make-$tag.log |
			    head -100
			cd /
			return 1
		fi
		grep -n -E 'warning:' $OUT/make-$tag.log | head -100 || true
		log "build $tag: objects done"
		cd /
		return 0
	fi
	log "build $tag: make -j$JOBS in $dir"
	start=$(date +%s)
	if ! SOURCE_DATE_EPOCH=$PUKARA_SOURCE_DATE_EPOCH \
	    PUKARA_BUILD_NUMBER=$PUKARA_BUILD_NUMBER \
	    KERNEL_LINK_SEED=$PUKARA_KERNEL_LINK_SEED \
	    make -j$JOBS >$OUT/make-$tag.log 2>&1; then
		echo "build $tag FAILED; the last lines of its log:"
		grep -n -E 'error|Error|\*\*\*' $OUT/make-$tag.log | head -60
		tail -30 $OUT/make-$tag.log
		return 1
	fi
	log "build $tag: done in $(( $(date +%s) - start )) s"
	mkdir -p $OUT/$tag
	autoinit $tag || return 1
	# Decision FK: no wireless stack in the kernel. The control: nm reads
	# this kernel's symbols (it finds ether_input).
	wlan=$(nm obj/bsd | grep -c ' ieee80211_')
	if ! nm obj/bsd | grep -q ' ether_input$'; then
		echo "build $tag: nm does not find ether_input in the kernel: the wireless check shows nothing"
		return 1
	fi
	echo "symbols that start with ieee80211_: $wlan" >$OUT/$tag/wireless.txt
	if [ "$wlan" != 0 ]; then
		echo "build $tag: the kernel holds $wlan symbols of net80211 (decision FK)"
		return 1
	fi
	# Decision FX: nor mobile broadband, umb(4).
	umb=$(nm obj/bsd | grep -c ' umb_')
	echo "symbols that start with umb_: $umb" >>$OUT/$tag/wireless.txt
	if [ "$umb" != 0 ]; then
		echo "build $tag: the kernel holds $umb symbols of umb(4) (decision FX)"
		return 1
	fi
	log "build $tag: no symbol of net80211 or of umb(4) in the kernel"
	# The stripped kernel comes back; the debug kernel stays in the guest.
	cp obj/bsd $OUT/$tag/bsd || return 1
	(cd obj && sha256 bsd *.o | sort) >$OUT/$tag/objects.sha256
	cp obj/lorder $OUT/$tag/lorder
	cp obj/vers.c $OUT/$tag/vers.c
	sha256 -q obj/bsd >$OUT/$tag/bsd.sha256
	cd /
}

if [ "$JOBS" = 1 ] && [ "$(sysctl -n hw.ncpufound)" != 1 ]; then
	echo "this guest runs the uniprocessor kernel on several processors:"
	echo "install the builder again (builder.py install --force)"
	exit 1
fi

status=0
for tree in $TREES; do
	case $tree in
	a)	root=/usr/src ;;
	*)	root=$STORE/tree-$tree/src
		# A second tree is built as another machine would: another
		# host name and another directory.
		hostname other-builder-$tree ;;
	esac
	sync_tree $root
	build $root $tree || status=1
done

if [ $status = 0 ] && [ -z "$OBJECTS" ] && [ "$TREES" != "${TREES% *}" ]; then
	first=${TREES%% *}
	for tree in ${TREES#* }; do
		if cmp -s $OUT/$first/bsd $OUT/$tree/bsd; then
			log "REPEATABLE: bsd of tree $tree equals bsd of tree $first:" \
			    "$(cat $OUT/$first/bsd.sha256)"
			echo "repeatable $first $tree $(cat $OUT/$first/bsd.sha256)" \
			    >>$OUT/repeatable.txt
		else
			log "NOT REPEATABLE: bsd of tree $tree differs from tree $first"
			diff $OUT/$first/objects.sha256 $OUT/$tree/objects.sha256 |
			    head -40 || true
			echo "differs $first $tree" >>$OUT/repeatable.txt
			status=1
		fi
		# One copy of an identical kernel is enough to bring back.
		cmp -s $OUT/$first/bsd $OUT/$tree/bsd && rm -f $OUT/$tree/bsd
	done
fi
sysctl -n kern.version >$OUT/builder-version.txt
exit $status
