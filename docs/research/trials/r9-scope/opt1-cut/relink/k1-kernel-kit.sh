#!/bin/sh
# R9-K1, single-user (securelevel 0, vexec off), run with --persist on a
# layer reset to the alpha image: give /usr/libexec/reorder_kernel a real
# kit, the prototype kernel's own objects (R9-K0: kernel.tgz with
# GENERIC.MP), in place of the alpha's no-op kit. reorder_kernel unpacks
# /usr/share/relink/kernel.tgz itself at the next boot. library_aslr stays
# NO; no flag, list entry or mode is changed.
set -u
echo "== K1 before"
sh $PKR_IN/probe.sh
cp $PKR_IN/kernel.tgz /usr/share/relink/kernel.tgz &&
    echo "kit in place: sha256 $(sha256 -q /usr/share/relink/kernel.tgz)"
ls -lo /usr/share/relink
sync
