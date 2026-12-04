# r5-true200.sh [PROGRAM]: run PROGRAM (default /usr/bin/true) 200 times.
i=0
while [ $i -lt 200 ]; do
	${1:-/usr/bin/true} >/dev/null
	i=$((i + 1))
done
