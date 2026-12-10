# R1 trial, mutation M5 (guest part, single-user mode, mutation layer only):
# /usr/pukara/bin/pukara-broker becomes a wrapper that says NOT confined; the
# real broker moves beside it; both are immutable and on a verification list
# re-signed with the trial's test release key (made on the host by
# mutate.sh). The list replaced must be the one the payload was made from.
set -e
b=/usr/pukara/bin
cmp -s /etc/pukara/vexec.manifest "$PKR_IN/vexec.manifest.orig" ||
	{ echo "M5: the image's list is not the one the payload was made from"; exit 1; }
chflags noschg $b/pukara-broker
mv $b/pukara-broker $b/pukara-broker.real
install -o root -g bin -m 555 "$PKR_IN/pukara-broker.wrapper" $b/pukara-broker
chflags schg $b/pukara-broker $b/pukara-broker.real
# Since stage 1 the list, its signature and their directory are immutable
# (decisions CM and CV); this shell is at securelevel 0. They get the flag
# back, so that the image differs from a healthy one in the broker only.
chflags noschg /etc/pukara /etc/pukara/vexec.manifest /etc/pukara/vexec.manifest.sig
install -o root -g wheel -m 644 "$PKR_IN/vexec.manifest" /etc/pukara/vexec.manifest
install -o root -g wheel -m 644 "$PKR_IN/vexec.manifest.sig" /etc/pukara/vexec.manifest.sig
chflags schg /etc/pukara/vexec.manifest /etc/pukara/vexec.manifest.sig /etc/pukara
signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig \
	-m /etc/pukara/vexec.manifest
echo "M5: the new list verifies with the image's key"
ls -lo $b
sha256 $b/pukara-broker $b/pukara-broker.real
grep 'pukara-broker' /etc/pukara/vexec.manifest
sync
