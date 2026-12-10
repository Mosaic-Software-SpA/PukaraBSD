#!/bin/sh
# Gate (decision CV): /etc is as the signed table says, the boot's check
# (/etc/pukara/rc.etc) sees each kind of change, and root cannot make such
# a change while the system runs at securelevel 2. Run as root on a booted
# system. Prints one line per check; exits 1 if a check fails, 2 if the
# script could not do its work.
#
# The check's own controls run on a copy of /etc in /tmp ("loose": a copy
# has no immutable flags). Not tested here: that the boot stops when the
# check fails (boot-test.py, step etc-fail-closed), and a table whose
# signature is wrong (rc.etc reads only /etc/pukara/etc.manifest).
#
# Known limit, shown below: /etc itself is not immutable (resolvd(8) makes
# /etc/resolv.conf anew there), so root can add a file to /etc while the
# system runs. The next boot stops for it.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
check="sh /etc/pukara/rc.etc check"
status=0

ok() { echo "ok: $*"; }
wrong() { echo "WRONG: $*"; status=1; }

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
level=$(sysctl -n kern.securelevel)

# 1. The system as it runs.
if out=$($check 2>&1); then
	ok "the system's /etc passes: $(echo "$out" | tail -1)"
else
	wrong "the system's /etc does not pass: $(echo "$out" | sed 3q | tr '\n' ' ')"
fi

# 2. The check sees each kind of change, on a copy.
scratch=$(mktemp -d /tmp/pkr-etc-gate.XXXXXXXXXX) || exit 2
trap 'rm -rf "$scratch"' 0
fresh() {
	rm -rf "$scratch/etc"
	cp -R /etc "$scratch/" || { echo "cannot copy /etc"; exit 2; }
}
# must_see TEXT WHAT: the check of the copy fails and prints TEXT.
must_see() {
	out=$($check "$scratch" loose 2>&1)
	code=$?
	if [ $code = 1 ] && echo "$out" | grep -qF -- "$1"; then
		ok "$2: the check fails and says '$1'"
	else
		wrong "$2: exit $code, and '$1' is not in: $(echo "$out" | sed 3q | tr '\n' ' ')"
	fi
}

fresh
if out=$($check "$scratch" loose 2>&1); then
	ok "control: an unchanged copy of /etc passes"
else
	wrong "control: an unchanged copy of /etc does not pass: $(echo "$out" | sed 3q | tr '\n' ' ')"
fi
out=$($check "$scratch" 2>&1)
if [ $? = 1 ] && echo "$out" | grep -q "is not immutable"; then
	ok "control: the same copy, whose files are not immutable, fails without 'loose'"
else
	wrong "a copy without immutable flags passes the full check"
fi

echo '# one line more' >>"$scratch/etc/pf.conf"
must_see "/etc/pf.conf is not the file of the release" "a file of the release with a line added"
fresh; rm "$scratch/etc/services"
must_see "/etc/services of the release is missing" "a file of the release removed"
fresh; echo 'echo planted' >"$scratch/etc/rc.local"
must_see "/etc/rc.local must not exist" "a file the table calls absent"
fresh; echo x >"$scratch/etc/planted.conf"
must_see "/etc/planted.conf is in no class of the table" "a file the table does not know"
fresh; echo x >"$scratch/etc/rc.d/planted"
must_see "/etc/rc.d/planted is in no class of the table" "a file the table does not know, in a directory"
fresh; rm "$scratch/etc/termcap"; ln -s /tmp/x "$scratch/etc/termcap"
must_see "/etc/termcap points to /tmp/x" "a link of the release pointed elsewhere"
fresh; rm "$scratch/etc/localtime"; echo x >"$scratch/etc/localtime"
must_see "/etc/localtime is a file; it may only be a link" "this machine's link made a file"
fresh; rm "$scratch/etc/fstab"; ln -s /tmp/x "$scratch/etc/fstab"
must_see "/etc/fstab is a link in no class of the table" "this machine's file made a link"
fresh; ln -s /tmp/x "$scratch/etc/planted"
must_see "/etc/planted is a link in no class of the table" "a link the table does not know"
fresh; chown nobody "$scratch/etc/hosts"
must_see "/etc/hosts is not owned by root" "this machine's file given to another user"
fresh; mkfifo "$scratch/etc/pipe"
must_see "/etc/pipe is neither a file, a link nor a directory" "a pipe"
fresh; echo x >"$scratch/etc/a b"
must_see "holds a name the table cannot hold" "a name with a space"
fresh; mkdir -p "$scratch/etc/x
FIXED /etc"
must_see "holds a name the table cannot hold" "a directory name with a newline"
# Where a link points is text too. A target with a newline could write
# facts of its own: here, the release's hash for a file that was changed.
# The link is one whose target is this machine's and is not compared.
fresh; echo '# one line more' >>"$scratch/etc/pf.conf"
hash=$(sed -n 's/^SHA256 (\/etc\/pf\.conf) = //p' /etc/pukara/etc.manifest)
rm "$scratch/etc/localtime"
ln -s "x
SHA256 (/etc/pf.conf) = $hash" "$scratch/etc/localtime"
[ ${#hash} = 64 ] || wrong "the table has no hash for /etc/pf.conf: the next two checks show nothing"
must_see "/etc/pf.conf is not the file of the release" "a changed file, and a link whose target writes the release's hash for it"
must_see "/etc/localtime is a link to a name the table cannot hold" "a link whose target has a newline"
fresh; rm "$scratch/etc/termcap"; ln -s "$(readlink /etc/termcap) x" "$scratch/etc/termcap"
must_see "/etc/termcap is a link to a name the table cannot hold" "a link of the release with a space and a word after its target"
fresh; mkdir "$scratch/etc/hostname.x"; echo x >"$scratch/etc/hostname.x/y"
must_see "/etc/hostname.x/y is in no class of the table" "a file in a directory whose name a pattern of the table fits"
fresh; chmod 666 "$scratch/etc/random.seed"
must_see "/etc/random.seed can be written by others than root" "a file the system writes, made writable for everybody"
fresh; echo 'no logins' >"$scratch/etc/nologin"
if out=$($check "$scratch" loose 2>&1); then
	ok "a left-over /etc/nologin passes (shutdown leaves it; rc removes it later in the boot)"
else
	wrong "a left-over /etc/nologin stops the boot: $(echo "$out" | sed 3q | tr '\n' ' ')"
fi
fresh
# This machine's own content is NOT checked: say so with a test, so that
# nobody reads this gate as more than it is.
echo '# changed' >>"$scratch/etc/hosts"
if $check "$scratch" loose >/dev/null 2>&1; then
	ok "known gap: a changed copy of /etc/hosts (this machine's own file) passes; its content waits for the machine record"
else
	wrong "a changed machine-local file fails the check: the table or this gate is out of date"
fi

# 3. At securelevel 2 root cannot make these changes on the running system.
if [ "$level" != 2 ]; then
	wrong "securelevel is $level, not 2: the refusals below would show nothing"
else
	# refused WHAT COMMAND...: the command must fail.
	refused() {
		what=$1; shift
		if out=$("$@" 2>&1); then
			wrong "$what: allowed"
		else
			ok "$what: refused ($(echo "$out" | tail -1))"
		fi
	}
	refused "adding a line to /etc/pf.conf" sh -c 'echo "# x" >>/etc/pf.conf'
	refused "removing /etc/services" rm /etc/services
	refused "renaming /etc/master.passwd" mv /etc/master.passwd /etc/master.passwd.x
	refused "pointing /etc/localtime elsewhere" ln -sf /usr/share/zoneinfo/GMT /etc/localtime
	refused "clearing the flag of /etc/rc" chflags noschg /etc/rc
	refused "a new file in /etc/rc.d" touch /etc/rc.d/planted
	refused "renaming the directory /etc/pukara" mv /etc/pukara /etc/pukara.x
	refused "replacing the table" sh -c 'echo x >/etc/pukara/etc.manifest'
	# The limit, and its control at once: /etc itself takes a new file.
	if touch /etc/pkr-gate-probe 2>/dev/null; then
		out=$($check 2>&1)
		code=$?
		rm -f /etc/pkr-gate-probe
		if [ $code = 1 ] && echo "$out" | grep -q "/etc/pkr-gate-probe is in no class"; then
			ok "known limit: root can add a file to /etc itself while the system runs; the check then fails and names it (file removed again)"
		else
			wrong "a new file in /etc was not seen by the check (exit $code)"
		fi
		[ -e /etc/pkr-gate-probe ] && wrong "/etc/pkr-gate-probe could not be removed: THE NEXT BOOT WILL STOP"
	else
		ok "root cannot add a file to /etc itself"
	fi
	if $check >/dev/null 2>&1; then
		ok "after all of this the system's /etc still passes"
	else
		wrong "after this gate the system's /etc no longer passes"
	fi
fi

exit $status
