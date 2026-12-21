# In her cell: five edit-compile-run rounds with the system's own cc (base
# set, listed) and comp80's headers and start file unpacked in her workspace;
# then one larger file.
cd "$HOME" || exit 1
F="-isystem $HOME/sysroot/usr/include -B$HOME/sysroot/usr/lib -O2 -Wall"
for i in 1 2 3 4 5; do
	sed "s/hello %s uid/hello %s edit $i uid/" src/hello.c >src/loop.c
	echo "round $i:"
	time cc $F -DVERSION='"loop"' -o bin/loop src/loop.c || exit 1
	bin/loop
done
cp /tmp/pkr-in/in/r5probe.c src/
echo "a larger file ($(wc -l <src/r5probe.c) lines):"
time cc $F -DVERSION='"local"' -o bin/r5probe-local src/r5probe.c || exit 1
bin/r5probe-local version
bin/r5probe-local id
