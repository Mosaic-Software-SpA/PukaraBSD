#!/bin/sh
# Installer trials, option 3, T4: the approval keys the setup stored are
# usable by the broker: a message signed on the host with the software test
# key verifies; one signed by an unknown key, or in another namespace, does not.
PATH=/sbin:/bin:/usr/sbin:/usr/bin
S=/etc/pukara/approval/allowed_signers
for sig in good other wrongns; do
	echo "-- $sig.sig"
	ssh-keygen -Y verify -f $S -I approver -n pukara-approval-v1 -s $PKR_IN/$sig.sig <$PKR_IN/msg 2>&1
	echo "verify exit $?"
done
