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
# The copy holds what both tables cover: /etc, and root's files outside it
# (decision FU). Plain cp -R: with -p the copies would be immutable too.
# cron's socket is not copied (cp says so and fails); the check allows a
# socket there and does not ask for one. A copied directory has the group
# of the directory it is made in, so cron's two get their own back.
fresh() {
	rm -rf "$scratch/etc" "$scratch/root" "$scratch/var"
	mkdir -p "$scratch/var/cron" || exit 2
	cp -R /etc /root "$scratch/" || { echo "cannot copy /etc and /root"; exit 2; }
	cp -R /var/cron/tabs /var/cron/atjobs "$scratch/var/cron/" 2>/dev/null
	[ -f "$scratch/var/cron/tabs/root" ] && [ -d "$scratch/var/cron/atjobs" ] ||
	    { echo "cannot copy cron's directories"; exit 2; }
	rm -f "$scratch/var/cron/tabs/.sock"
	for d in tabs atjobs; do
		chown "$(stat -f %u:%g /var/cron/$d)" "$scratch/var/cron/$d" &&
		    chmod "$(stat -f %Mp%Lp /var/cron/$d)" "$scratch/var/cron/$d" ||
		    { echo "cannot give the copy of /var/cron/$d its owner and mode"; exit 2; }
	done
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
# Decision FU: root's files outside /etc.
fresh; echo '@reboot /tmp/planted' >>"$scratch/var/cron/tabs/root"
must_see "/var/cron/tabs/root is not the file of the release" "a line added to root's crontab"
fresh; echo '* * * * * /tmp/planted' >"$scratch/var/cron/tabs/daemon"
must_see "/var/cron/tabs/daemon is in no class of the table" "a crontab for another user"
fresh; echo 'ssh-ed25519 AAAA planted' >>"$scratch/root/.ssh/authorized_keys"
must_see "/root/.ssh/authorized_keys is not the file of the release" "a key added to root's authorized_keys"
fresh; echo '/tmp/planted' >>"$scratch/root/.profile"
must_see "/root/.profile is not the file of the release" "a line added to root's .profile"
fresh; echo '/tmp/planted' >"$scratch/root/.kshrc"
must_see "/root/.kshrc is in no class of the table" "a shell start-up file the release does not have"
fresh; echo x >"$scratch/var/cron/atjobs/1234567890.c"
must_see "/var/cron/atjobs/1234567890.c is in no class of the table" "a job of at(1)"
fresh; echo x >"$scratch/var/cron/tabs/.sock"
must_see "/var/cron/tabs/.sock is a file; it may only be a socket" "a file where cron's socket belongs"
# Directories: whoever may write one adds and renames files in it, and
# /etc is not immutable on a running system. Decision GO: each is in the
# table with its owner, group and mode, compared exactly.
fresh; chmod 777 "$scratch/etc"
must_see "/etc is a directory with owner, group and mode 0:0:0777; the release has 0:0:0755" "/etc made writable by everybody"
fresh; chown 20007 "$scratch/etc"
must_see "/etc is a directory with owner, group and mode 20007:0:0755; the release has 0:0:0755" "/etc given to another user"
fresh; chmod 775 "$scratch/etc/ssh"
must_see "/etc/ssh is a directory with owner, group and mode 0:0:0775; the release has 0:0:0755" "a directory below /etc made writable by its group"
fresh; chmod 755 "$scratch/etc/ssl/private"
must_see "/etc/ssl/private is a directory with owner, group and mode 0:0:0755; the release has 0:0:0700" "a directory the release ships closed (700) opened for reading (755)"
fresh; chgrp 20007 "$scratch/etc/ssh"
must_see "/etc/ssh is a directory with owner, group and mode 0:20007:0755; the release has 0:0:0755" "a directory below /etc given to another group"
fresh; mkdir -m 755 "$scratch/etc/planted.d"
must_see "/etc/planted.d is a directory the table does not have (owner, group and mode 0:0:0755)" "a new directory in /etc, empty, root's, mode 755"
fresh; mkdir -m 700 "$scratch/root/.config"
must_see "/root/.config is a directory the table does not have (owner, group and mode 0:0:0700)" "a new directory in /root, empty, root's, mode 700"
fresh; chmod 1777 "$scratch/var/cron/tabs"
must_see "/var/cron/tabs is a directory with owner, group and mode 0:66:1777; the release has 0:66:1730" "the crontab directory made writable by everybody"
fresh; chgrp 20007 "$scratch/var/cron/atjobs"
must_see "/var/cron/atjobs is a directory with owner, group and mode 0:20007:1770; the release has 0:66:1770" "the directory of at(1) given to another group"
# Decision GD: the file the boot loader obeys must be there, so that none
# can be made on a running system.
fresh; rm -f "$scratch/etc/boot.conf"
must_see "/etc/boot.conf must be there, and is missing" "/etc/boot.conf removed"
# Decision FR: the two files of this machine that run commands at boot.
fresh; echo 'pkill_flags=NO; touch /tmp/planted' >>"$scratch/etc/rc.conf.local"
must_see "/etc/rc.conf.local is not the file of the release" "a line added to rc.conf.local, which /etc/rc reads as shell"
fresh; printf 'inet autoconf\n!touch /tmp/planted\n' >"$scratch/etc/hostname.pkr0"
must_see "/etc/hostname.pkr0 has a line that is not one of" "a hostname.if with a command line"
fresh; echo 'inet 192.0.2.7 255.255.255.0' >"$scratch/etc/hostname.pkr0"
must_see "/etc/hostname.pkr0 has a line that is not one of" "a hostname.if with an address of its own"
fresh; printf 'inet autoconf\ninet6 autoconf\nup\n' >"$scratch/etc/hostname.pkr0"
if out=$($check "$scratch" loose 2>&1); then
	ok "control: a hostname.if with the three lines of the fixed set passes"
else
	wrong "control: a hostname.if with only lines of the fixed set fails: $(echo "$out" | sed 3q | tr '\n' ' ')"
fi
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
	refused "adding a line to root's crontab" sh -c 'echo "@reboot /tmp/x" >>/var/cron/tabs/root'
	refused "adding a key to root's authorized_keys" sh -c 'echo "ssh-ed25519 AAAA x" >>/root/.ssh/authorized_keys'
	refused "adding a line to /root/.profile" sh -c 'echo "/tmp/x" >>/root/.profile'
	refused "a new file in /root" touch /root/.kshrc
	refused "a new file in /root/.ssh" touch /root/.ssh/authorized_keys2
	# The crontabs and the jobs of at(1): both directories are immutable
	# from the boot on, so nobody adds a crontab or a job that would run
	# until the next boot stops for it. The user is the first ordinary
	# one, or nobody where there is none.
	for d in /var/cron/tabs /var/cron/atjobs; do
		[ "$(find $d -prune -flags -schg)" = $d ] && ok "$d is immutable" ||
		    wrong "$d is not immutable"
	done
	user=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1; exit }' /etc/passwd)
	[ -n "$user" ] || user=nobody
	echo '* * * * * /tmp/planted' >"$scratch/crontab"
	refused "crontab -u $user by root" crontab -u $user "$scratch/crontab"
	[ -e /var/cron/tabs/$user ] && wrong "/var/cron/tabs/$user exists after crontab -u"
	refused "a new file in /var/cron/tabs" touch /var/cron/tabs/planted
	rm -f /var/cron/tabs/planted
	refused "a job of at(1)" sh -c 'echo /tmp/planted | at now + 1 hour'
	[ -z "$(ls -A /var/cron/atjobs)" ] || wrong "/var/cron/atjobs is not empty: $(ls -A /var/cron/atjobs | tr '\n' ' ')"
	# The control: root's own crontab is still there to read, and cron runs.
	if out=$(crontab -l 2>&1) && [ -n "$out" ]; then
		ok "control: crontab -l shows root's crontab ($(echo "$out" | grep -c .) lines)"
	else
		wrong "control: crontab -l does not work: $(echo "$out" | tail -1)"
	fi
	if pid=$(pgrep -x cron); then
		ok "control: cron runs (pid $(echo $pid))"
	else
		wrong "control: cron does not run"
	fi
	refused "removing /etc/services" rm /etc/services
	refused "renaming /etc/master.passwd" mv /etc/master.passwd /etc/master.passwd.x
	refused "pointing /etc/localtime elsewhere" ln -sf /usr/share/zoneinfo/GMT /etc/localtime
	refused "clearing the flag of /etc/rc" chflags noschg /etc/rc
	refused "a new file in /etc/rc.d" touch /etc/rc.d/planted
	refused "renaming the directory /etc/pukara" mv /etc/pukara /etc/pukara.x
	refused "replacing the table" sh -c 'echo x >/etc/pukara/etc.manifest'
	# Decision GM: the root directory is immutable, so no name in it is
	# renamed, removed or added. /etc cannot be moved away and another
	# put in its place; no kernel can be planted for the boot loader.
	# Whatever is allowed here is undone at once.
	[ "$(find / -prune -flags -schg)" = / ] && ok "the root directory is immutable" ||
	    wrong "the root directory is not immutable"
	refused "renaming /etc" mv /etc /etc.pkr-x
	[ -d /etc.pkr-x ] && mv /etc.pkr-x /etc
	refused "renaming /sbin" mv /sbin /sbin.pkr-x
	[ -d /sbin.pkr-x ] && mv /sbin.pkr-x /sbin
	refused "a new file /bsd.upgrade" touch /bsd.upgrade
	rm -f /bsd.upgrade
	refused "a new directory in /" mkdir /pkr-x
	rmdir /pkr-x 2>/dev/null
	# Decision CP, in part: the kernel files are immutable (rc.securelevel),
	# so none can be written to.
	for f in /bsd /bsd.base /bsd.rd /bsd.booted; do
		[ "$(find $f -flags -schg 2>/dev/null)" = $f ] && ok "$f is immutable" ||
		    wrong "$f is not immutable"
	done
	[ "$(stat -f %i /bsd)" = "$(stat -f %i /bsd.booted)" ] &&
	    ok "/bsd.booted is /bsd (inode $(stat -f %i /bsd))" ||
	    wrong "/bsd.booted is not a hard link of /bsd"
	size=$(stat -f %z /bsd)
	refused "appending to /bsd" sh -c 'echo x >>/bsd'
	refused "clearing the flag of /bsd" chflags noschg /bsd
	[ "$(stat -f %z /bsd)" = "$size" ] || wrong "/bsd changed size ($size bytes before)"
	probe=$(mktemp /var/tmp/pkr-append.XXXXXXXXXX) &&
	    echo a >>"$probe" && echo b >>"$probe" && [ "$(wc -l <"$probe" | tr -d ' ')" = 2 ] &&
	    ok "control: an ordinary new file in /var/tmp can be appended to" ||
	    wrong "control: a new file in /var/tmp could not be appended to"
	rm -f "$probe"
	# OpenBSD's kernel relinking: the kit does nothing (decision CG), and
	# /usr/libexec/reorder_kernel only reads /bsd. What it said last.
	line=$(grep 'reorder_kernel' /var/log/messages | tail -n 1)
	case $line in
	*"kernel relinking done"*) ok "the last line of reorder_kernel in /var/log/messages:${line#*reorder_kernel}" ;;
	*) wrong "reorder_kernel did not say it was done: '${line:-nothing in /var/log/messages}'" ;;
	esac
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
