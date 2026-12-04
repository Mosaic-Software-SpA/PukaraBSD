# R1 trial, mutation M6 (guest part, single-user mode, mutation layer only):
# mkfifo fails for root's login shell: /usr/pukara/mut-bin/mkfifo is a link
# to /usr/bin/false (listed and immutable, so it runs), and /root/.profile
# puts that directory first in PATH. No listed file changes.
set -e
echo "before: $(type mkfifo)"
mkdir -p /usr/pukara/mut-bin
ln -sf /usr/bin/false /usr/pukara/mut-bin/mkfifo
printf '\n# R1 trial, mutation M6: mkfifo fails\nPATH=/usr/pukara/mut-bin:$PATH\nexport PATH\n' >>/root/.profile
tail -n 4 /root/.profile
ls -l /usr/pukara/mut-bin
(
	. /root/.profile
	echo "after, for a login shell: $(type mkfifo)"
	if mkfifo /tmp/m6-check.$$ 2>/dev/null; then echo "M6: mkfifo still works"; exit 1; fi
	echo "M6: mkfifo fails, as wanted"
)
sync
