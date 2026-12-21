#!/bin/sh
# R5 option 1: one guest session for the setup (s1) and C1, C2, C7 (s2a).
# the session copies only this script; the other two come in $PKR_IN
d=$PKR_IN
sh "$d/s1-setup.sh"
echo "== s1 exit $?"
sh "$d/s2a-c1-c2-c7.sh"
echo "== s2a exit $?"
