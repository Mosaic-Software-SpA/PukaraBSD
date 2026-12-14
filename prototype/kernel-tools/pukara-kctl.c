/*
 * PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
 *
 * pukara-kctl: the userland side of the kernel prototype in
 * patches/prototype/0101 (cells, load-time verification). One small program
 * so that the boot test and the broker's workers have something to call.
 *
 * Copyright (c) 2026 Mosaic Software SpA
 *
 * Permission to use, copy, modify, and distribute this software for any
 * purpose with or without fee is hereby granted, provided that the above
 * copyright notice and this permission notice appear in all copies.
 *
 * THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
 * WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
 * MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
 * ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
 * WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
 * ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
 * OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
 */

#include <sys/types.h>
#include <sys/event.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/ktrace.h>
#include <sys/ptrace.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/wait.h>

#include <ctype.h>
#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

/*
 * These mirror sys/sys/pukara.h and sys/sys/sysctl.h of the patched kernel.
 * The image's /usr/include comes from the unpatched release, so they are
 * repeated here; test.sh compares them with the patch.
 */
#define KERN_PUKARA			92
#define KERN_PUKARA_CELL		1
#define KERN_PUKARA_CELLOF		2
#define KERN_PUKARA_CELLKILL		3
#define KERN_PUKARA_CELLMAXPROC		4
#define KERN_PUKARA_VEXEC_ADD		5
#define KERN_PUKARA_VEXEC_MODE		6
#define KERN_PUKARA_VEXEC_COUNT		7
#define KERN_PUKARA_VEXEC_DENIED	8
#define KERN_PUKARA_CELLNEW		9
#define KERN_PUKARA_VEXEC_HASHED	10

/*
 * OpenBSD's headers name no largest uid or gid. Both are 32-bit unsigned
 * there, and -1 means "leave unchanged" to setresuid(2) and setresgid(2),
 * so the largest one accepted is one less than that.
 */
#ifndef UID_MAX
#define UID_MAX		UINT_MAX
#endif
#ifndef GID_MAX
#define GID_MAX		UINT_MAX
#endif

#define HASHLEN		32
#define BATCH		1024		/* hashes per sysctl call */
#define MAXHASHES	65536

static int
get_int(int id, int extra, int have_extra, int *value)
{
	int mib[4] = { CTL_KERN, KERN_PUKARA, id, extra };
	size_t len = sizeof(*value);

	return (sysctl(mib, have_extra ? 4 : 3, value, &len, NULL, 0));
}

static int
set_int(int id, int value, int *old)
{
	int mib[3] = { CTL_KERN, KERN_PUKARA, id };
	size_t len = sizeof(*old);

	return (sysctl(mib, 3, old, old != NULL ? &len : NULL, &value,
	    sizeof(value)));
}

/*
 * Ask the kernel for a new cell: this process enters it at its next exec.
 * The kernel gives each number out once; nothing else can enter the cell.
 * Until the exec, this process can make no child.
 */
static int
cell_new(void)
{
	int cell;

	if (get_int(KERN_PUKARA_CELLNEW, 0, 0, &cell) == -1)
		err(1, "cannot ask for a new cell");
	return (cell);
}

static long
number(const char *text, long low, long high, const char *what)
{
	const char *errstr;
	long value;

	value = strtonum(text, low, high, &errstr);
	if (errstr != NULL)
		errx(2, "%s is %s: %s", what, errstr, text);
	return (value);
}

static __dead void
usage(void)
{
	fprintf(stderr,
	    "usage: pukara-kctl cell-exec [-t] [-d dir] [-p promises] uid gid command [arg ...]\n"
	    "           (-t: with a new terminal of the cell's own, relayed to this one)\n"
	    "       pukara-kctl cell-exec-unchecked uid gid[,group ...] command [arg ...]\n"
	    "           (for tests only: the kernel must refuse what this lets through)\n"
	    "       pukara-kctl as-user uid gid[,group ...] command [arg ...]\n"
	    "       pukara-kctl cell-self | cell-of pid | cell-count cell\n"
	    "       pukara-kctl cell-kill cell | cell-kill-once cell | cell-maxproc [n]\n"
	    "       pukara-kctl vexec-add manifest | vexec-mode report|enforce\n"
	    "       pukara-kctl vexec-status | vexec-hashed | session\n"
	    "       pukara-kctl try-attach pid | try-mprotect-exec file |\n"
	    "           try-mmap-exec file\n"
	    "       pukara-kctl cell-exec-holding none|child|tracee|attach=pid|nosession|leader|fds|sigio|ctty|ktrace=pid:file:wait|ktracefd=pid:file:wait cell|host uid gid command [arg ...]\n"
	    "       pukara-kctl try-pending fork|kill|nokill|renew|renew-nokill|thread uid gid\n"
	    "       pukara-kctl self\n"
	    "       pukara-kctl try-mount-update path noexec|nosuid|nodev|rdonly\n"
	    "       pukara-kctl try-mount-new path [root]\n"
	    "           (for tests only: enter a cell while holding a host process)\n"
	    "       pukara-kctl try-answers pid | try-threads n\n"
	    "       pukara-kctl try-swap file find replace |\n"
	    "           try-mapwrite file find replace\n"
	    "           (for tests only: two ways to change a file's bytes)\n");
	exit(2);
}

/* Become uid and gid for good, with one group and nothing left of root. */
static void
drop_to(uid_t uid, gid_t gid)
{
	if (uid == 0 || gid == 0)
		errx(1, "user ID 0 and group ID 0 are not accepted");
	if (setgroups(1, &gid) == -1)
		err(1, "setgroups");
	if (setresgid(gid, gid, gid) == -1)
		err(1, "setresgid");
	if (setresuid(uid, uid, uid) == -1)
		err(1, "setresuid");
	if (getuid() != uid || geteuid() != uid || getgid() != gid ||
	    getegid() != gid || setuid(0) != -1)
		errx(1, "privileges were not dropped");
}

static __dead void
run(char **argv, const char *dir)
{
	static char *env[] = {
		"PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin",
		"HOME=/",
		"TERM=dumb",
		NULL
	};

	if (dir != NULL && chdir(dir) == -1)
		err(1, "chdir %s", dir);
	/*
	 * Nothing of the launcher's open files reaches the command.
	 * closefrom(2) fails with EBADF when no descriptor from 3 up is
	 * open: then there is nothing to close.
	 */
	if (closefrom(3) == -1 && errno != EBADF)
		err(1, "closefrom");
	execve(argv[0], argv, env);
	err(126, "exec %s", argv[0]);
}

/*
 * Give the process a session of its own, so that the cell shares no
 * session, process group or controlling terminal with the launcher. A
 * process group leader cannot start a session; then fork once: the child
 * goes on in a new session, the parent waits and exits as the child did
 * (128 + the signal if it was killed).
 */
static void
new_session(void)
{
	pid_t pid;
	int status;

	if (setsid() != -1)
		return;
	if (errno != EPERM)
		err(1, "setsid");
	switch (pid = fork()) {
	case -1:
		err(1, "fork");
	case 0:
		if (setsid() == -1)
			err(1, "setsid");
		return;
	}
	while (waitpid(pid, &status, 0) == -1)
		if (errno != EINTR)
			err(1, "waitpid");
	if (WIFSIGNALED(status))
		exit(128 + WTERMSIG(status));
	exit(WEXITSTATUS(status));
}

/* This program's own path, for the exec of take-tty inside a cell. */
static const char *self_path = "/usr/pukara/bin/pukara-kctl";

static struct termios relay_saved;
static int relay_raw;
static volatile sig_atomic_t relay_stop, relay_winch;

static void
relay_restore(void)
{
	if (relay_raw)
		(void)tcsetattr(STDIN_FILENO, TCSANOW, &relay_saved);
}

static void
relay_signal(int sig)
{
	if (sig == SIGWINCH)
		relay_winch = 1;
	else
		relay_stop = sig;
}

/* Write all of it, or give up on this direction. */
static int
relay_write(int fd, const char *buf, ssize_t n)
{
	ssize_t w;

	while (n > 0 && !relay_stop) {
		if ((w = write(fd, buf, n)) == -1) {
			if (errno == EINTR || errno == EAGAIN)
				continue;
			return (-1);
		}
		buf += w;
		n -= w;
	}
	return (0);
}

/*
 * The host side of a cell's terminal: copy what this process reads to the
 * controlling side of the pseudo-terminal, and what comes out of it to
 * this process's output, until the cell's first process has ended; then
 * exit as that process did. Runs as the launcher, outside every cell, so
 * nothing the cell does may hold it:
 *
 * - what it reads waits in a buffer, and is written to the cell only as
 *   the cell takes it; while the buffer is full, no more is read, and the
 *   cell's output is copied all the same;
 * - when the first process has ended, what is left of its output is copied
 *   for at most two seconds, whatever other processes of the cell write;
 * - a signal that would end it restores the terminal first; its exit
 *   closes the controlling side, which hangs up the cell's terminal.
 *
 * At the end of its input, when that is no terminal, it sends the cell's
 * terminal its end-of-file character once. It does not look at what the
 * cell writes: that reaches the operator's terminal as it is.
 */
static __dead void
relay(int master, pid_t child)
{
	static const int sigs[] = { SIGHUP, SIGINT, SIGTERM, SIGQUIT, SIGWINCH };
	struct sigaction sa;
	struct timespec now, end;
	struct pollfd pfd[2];
	struct termios raw, tio;
	struct winsize ws;
	char in[4096], out[4096];
	size_t inlen = 0, i;
	ssize_t n;
	int status = 0, gone = 0, quiet = 0, flags;

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = relay_signal;	/* no SA_RESTART: poll and wait end */
	sigemptyset(&sa.sa_mask);
	for (i = 0; i < sizeof(sigs) / sizeof(sigs[0]); i++)
		(void)sigaction(sigs[i], &sa, NULL);
	if (tcgetattr(STDIN_FILENO, &relay_saved) == 0) {
		raw = relay_saved;
		cfmakeraw(&raw);
		if (tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0) {
			relay_raw = 1;
			atexit(relay_restore);
		}
	}
	if ((flags = fcntl(master, F_GETFL)) == -1 ||
	    fcntl(master, F_SETFL, flags | O_NONBLOCK) == -1)
		err(1, "the new terminal");
	pfd[0].fd = master;
	pfd[1].fd = STDIN_FILENO;
	while (!relay_stop) {
		if (relay_winch) {
			relay_winch = 0;
			if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0)
				(void)ioctl(master, TIOCSWINSZ, &ws);
		}
		if (!gone && waitpid(child, &status, WNOHANG) == child) {
			gone = 1;
			clock_gettime(CLOCK_MONOTONIC, &end);
			end.tv_sec += 2;
		}
		if (gone) {
			clock_gettime(CLOCK_MONOTONIC, &now);
			if (timespeccmp(&now, &end, >))
				break;
		}
		pfd[0].events = POLLIN | (inlen > 0 ? POLLOUT : 0);
		pfd[1].events = inlen < sizeof(in) ? POLLIN : 0;
		pfd[0].revents = pfd[1].revents = 0;
		if (poll(pfd, 2, 100) == -1) {
			if (errno == EINTR)
				continue;
			break;
		}
		if (pfd[0].revents & (POLLIN | POLLHUP | POLLERR)) {
			n = read(master, out, sizeof(out));
			if (n > 0) {
				quiet = 0;
				if (relay_write(STDOUT_FILENO, out, n) == -1)
					break;
			} else if (n == 0 ||
			    (errno != EINTR && errno != EAGAIN)) {
				/* Every process closed the cell's side. */
				break;
			}
		} else if (gone && ++quiet >= 3)
			break;
		if (inlen > 0 && (pfd[0].revents & POLLOUT)) {
			n = write(master, in, inlen);
			if (n > 0) {
				memmove(in, in + n, inlen - n);
				inlen -= n;
			} else if (n == -1 && errno != EINTR && errno != EAGAIN)
				inlen = 0;
		}
		if (pfd[1].fd != -1 && inlen < sizeof(in) &&
		    (pfd[1].revents & (POLLIN | POLLHUP | POLLERR))) {
			n = read(STDIN_FILENO, in + inlen, sizeof(in) - inlen);
			if (n > 0)
				inlen += n;
			else if (n == 0 || (errno != EINTR && errno != EAGAIN)) {
				pfd[1].fd = -1;
				/* inlen is below the buffer's size here. */
				if (n == 0 && !relay_raw &&
				    tcgetattr(master, &tio) == 0 &&
				    tio.c_cc[VEOF] != _POSIX_VDISABLE)
					in[inlen++] = tio.c_cc[VEOF];
			}
		}
	}
	relay_restore();
	relay_raw = 0;
	/* Hang up the cell's terminal, then learn how the process ended. */
	close(master);
	while (!gone && !relay_stop) {
		if (waitpid(child, &status, 0) == child)
			gone = 1;
		else if (errno != EINTR)
			break;
	}
	if (relay_stop)
		exit(128 + relay_stop);
	if (!gone)
		exit(1);
	if (WIFSIGNALED(status))
		exit(128 + WTERMSIG(status));
	exit(WEXITSTATUS(status));
}

/*
 * Decision GN: nothing enters a cell with a terminal of a host session as
 * descriptor 0, 1 or 2. A cell that needs a terminal is given a new one:
 * a pseudo-terminal that no session controls. This returns in a child
 * process that has its cell side as descriptors 0 to 2 and is owned by
 * uid; the parent stays outside as the relay. The child is the process
 * that enters, so it has no child of its own (the kernel's rule).
 */
static void
own_terminal(uid_t uid)
{
	struct winsize ws;
	const char *name;
	int master, slave;
	pid_t pid;

	if ((master = posix_openpt(O_RDWR | O_NOCTTY)) == -1)
		err(1, "posix_openpt");
	if (grantpt(master) == -1 || unlockpt(master) == -1 ||
	    (name = ptsname(master)) == NULL)
		err(1, "the new terminal");
	if ((slave = open(name, O_RDWR | O_NOCTTY)) == -1)
		err(1, "%s", name);
	if (fchown(slave, uid, (gid_t)-1) == -1)
		err(1, "fchown %s", name);
	if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0)
		(void)ioctl(slave, TIOCSWINSZ, &ws);
	switch (pid = fork()) {
	case -1:
		err(1, "fork");
	case 0:
		close(master);
		if (dup2(slave, STDIN_FILENO) == -1 ||
		    dup2(slave, STDOUT_FILENO) == -1 ||
		    dup2(slave, STDERR_FILENO) == -1)
			err(1, "dup2");
		if (slave > STDERR_FILENO)
			close(slave);
		return;
	}
	close(slave);
	relay(master, pid);
}

/*
 * Runs inside a cell, as the cell's first process: make the terminal it
 * was given (descriptor 0, one that no session controls) the controlling
 * terminal of its session, then run the command.
 */
static __dead void
take_tty(int argc, char **argv)
{
	const char *promises = NULL;

	if (argc >= 2 && strcmp(argv[0], "-p") == 0) {
		promises = argv[1];
		argc -= 2;
		argv += 2;
	}
	if (argc < 1 || argv[0][0] != '/')
		usage();
	if (ioctl(STDIN_FILENO, TIOCSCTTY, NULL) == -1)
		err(1, "cannot take the terminal");
	/* The ceiling that cell-exec -p asked for, from here on. */
	if (promises != NULL && pledge(NULL, promises) == -1)
		err(1, "pledge ceiling");
	run(argv, NULL);
}

/*
 * Enter a new cell: a session of its own, ask the kernel for the cell (it
 * takes effect at exec), give up root, exec. The host learns the cell's
 * number from the process (cell-of). If anything fails nothing runs: there is no
 * fallback outside a cell (decision R, "fail closed").
 */
static __dead void
cell_exec(int argc, char **argv)
{
	const char *dir = NULL, *promises = NULL;
	char **targv;
	int ch, i, n, own, tflag = 0;
	uid_t uid;
	gid_t gid;

	while ((ch = getopt(argc, argv, "d:p:t")) != -1) {
		switch (ch) {
		case 'd':
			dir = optarg;
			break;
		case 't':
			tflag = 1;
			break;
		case 'p':
			promises = optarg;
			break;
		default:
			usage();
		}
	}
	argc -= optind;
	argv += optind;
	if (argc < 3)
		usage();
	uid = number(argv[0], 1, UID_MAX - 1, "uid");
	gid = number(argv[1], 1, GID_MAX - 1, "gid");
	if (argv[2][0] != '/')
		errx(2, "the command must be an absolute path");

	if (get_int(KERN_PUKARA_CELL, 0, 0, &own) == -1)
		err(1, "this kernel has no cells");
	if (own != 0)
		errx(1, "already in cell %d", own);
	if (tflag)
		own_terminal(uid);
	new_session();
	(void)cell_new();
	drop_to(uid, gid);
	if (tflag) {
		/*
		 * Inside, this program first takes the terminal, and then
		 * sets the ceiling: taking a terminal is not in every
		 * ceiling a command is given.
		 */
		if ((targv = calloc(argc + 3, sizeof(*targv))) == NULL)
			err(1, NULL);
		n = 0;
		targv[n++] = (char *)self_path;
		targv[n++] = "take-tty";
		if (promises != NULL) {
			targv[n++] = "-p";
			targv[n++] = (char *)promises;
		}
		for (i = 2; i < argc; i++)
			targv[n++] = argv[i];
		run(targv, dir);
	}
	/* A ceiling on what the command and its descendants may pledge. */
	if (promises != NULL && pledge(NULL, promises) == -1)
		err(1, "pledge ceiling");
	run(argv + 2, dir);
}

/*
 * For tests only: the kernel must refuse what this lets through. It starts
 * a command in a cell the way cell-exec does, but without the tool's own
 * refusal of ID 0 and with exactly the IDs given: real, effective and saved
 * user ID uid; real, effective and saved group ID gid; as supplementary
 * groups those listed after gid (none if none are). Whenever one of them is
 * 0, the exec that enters the cell must fail with EPERM; run() then exits
 * 126.
 */
static __dead void
cell_exec_unchecked(int argc, char **argv)
{
	gid_t groups[NGROUPS_MAX], have[NGROUPS_MAX], gid, rgid, egid, sgid;
	uid_t uid, ruid, euid, suid;
	char *list, *word;
	int own, ngroups = 0, n, i;

	if (argc < 4)
		usage();
	uid = number(argv[1], 0, UID_MAX - 1, "uid");
	if ((list = strdup(argv[2])) == NULL)
		err(1, NULL);
	gid = number(strsep(&list, ","), 0, GID_MAX - 1, "gid");
	while ((word = strsep(&list, ",")) != NULL) {
		if (ngroups == NGROUPS_MAX)
			errx(2, "more than %d supplementary groups",
			    NGROUPS_MAX);
		groups[ngroups++] = number(word, 0, GID_MAX - 1, "group");
	}
	if (argv[3][0] != '/')
		errx(2, "the command must be an absolute path");

	if (get_int(KERN_PUKARA_CELL, 0, 0, &own) == -1)
		err(1, "this kernel has no cells");
	if (own != 0)
		errx(1, "already in cell %d", own);
	new_session();
	(void)cell_new();
	if (setgroups(ngroups, groups) == -1)
		err(1, "setgroups");
	if (setresgid(gid, gid, gid) == -1)
		err(1, "setresgid");
	if (setresuid(uid, uid, uid) == -1)
		err(1, "setresuid");
	/* Exactly the IDs asked for, or nothing runs. */
	if (getresuid(&ruid, &euid, &suid) == -1 ||
	    getresgid(&rgid, &egid, &sgid) == -1 ||
	    (n = getgroups(NGROUPS_MAX, have)) == -1)
		err(1, "cannot read the IDs back");
	if (ruid != uid || euid != uid || suid != uid || rgid != gid ||
	    egid != gid || sgid != gid || n != ngroups)
		errx(1, "the IDs are not those asked for");
	for (i = 0; i < n; i++)
		if (have[i] != groups[i])
			errx(1, "the groups are not those asked for");
	run(argv + 3, NULL);
}

static __dead void
as_user(int argc, char **argv)
{
	gid_t gid, groups[NGROUPS_MAX];
	char *list, *word;
	int ngroups = 0;
	uid_t uid;

	if (argc < 4)
		usage();
	uid = number(argv[1], 1, UID_MAX - 1, "uid");
	if (strchr(argv[2], ',') == NULL) {
		gid = number(argv[2], 1, GID_MAX - 1, "gid");
		drop_to(uid, gid);
		run(argv + 3, NULL);
	}
	/*
	 * For tests: the group, then supplementary groups, as
	 * cell-exec-unchecked takes them, for a control outside every cell.
	 */
	if ((list = strdup(argv[2])) == NULL)
		err(1, NULL);
	gid = number(strsep(&list, ","), 1, GID_MAX - 1, "gid");
	while ((word = strsep(&list, ",")) != NULL) {
		if (ngroups == NGROUPS_MAX)
			errx(2, "more than %d supplementary groups",
			    NGROUPS_MAX);
		groups[ngroups++] = number(word, 1, GID_MAX - 1, "group");
	}
	if (setgroups(ngroups, groups) == -1)
		err(1, "setgroups");
	if (setresgid(gid, gid, gid) == -1)
		err(1, "setresgid");
	if (setresuid(uid, uid, uid) == -1)
		err(1, "setresuid");
	run(argv + 3, NULL);
}

/* Count the processes of one cell, as the host sees them. */
static int
cell_count(int cell)
{
	int mib[6] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0,
	    sizeof(struct kinfo_proc), 0 };
	struct kinfo_proc *procs;
	size_t len, i, n;
	int count = 0, theirs;

	if (sysctl(mib, 6, NULL, &len, NULL, 0) == -1)
		err(1, "kern.proc");
	len += len / 4;
	if ((procs = malloc(len)) == NULL)
		err(1, NULL);
	mib[5] = len / sizeof(struct kinfo_proc);
	if (sysctl(mib, 6, procs, &len, NULL, 0) == -1)
		err(1, "kern.proc");
	n = len / sizeof(struct kinfo_proc);
	for (i = 0; i < n; i++) {
		if (get_int(KERN_PUKARA_CELLOF, procs[i].p_pid, 1,
		    &theirs) == 0 && theirs == cell)
			count++;
	}
	free(procs);
	return (count);
}

/* Kill a cell and wait until nothing of it is left. */
static int
cell_kill(int cell)
{
	int round, signalled;

	for (round = 0; round < 200; round++) {
		if (set_int(KERN_PUKARA_CELLKILL, cell, &signalled) == -1)
			err(1, "cannot kill cell %d", cell);
		if (signalled == 0 && cell_count(cell) == 0) {
			printf("cell %d: empty after %d rounds\n", cell,
			    round + 1);
			return (0);
		}
		usleep(50000);
	}
	warnx("cell %d still has %d processes", cell, cell_count(cell));
	return (1);
}

static int
hexval(int c)
{
	if (c >= '0' && c <= '9')
		return (c - '0');
	if (c >= 'a' && c <= 'f')
		return (c - 'a' + 10);
	return (-1);
}

/*
 * Load the hashes of a manifest into the kernel. The manifest has lines
 * of the form "SHA256 (path) = 64 hex digits"; any other line is an error.
 * Whoever calls this has verified the manifest's signature first.
 */
static int
vexec_add(const char *path)
{
	int mib[3] = { CTL_KERN, KERN_PUKARA, KERN_PUKARA_VEXEC_ADD };
	unsigned char *buf;
	char *line = NULL, *hex;
	size_t size = 0, n = 0, i, done;
	ssize_t len;
	FILE *fp;

	if ((fp = fopen(path, "r")) == NULL)
		err(1, "%s", path);
	if ((buf = calloc(MAXHASHES, HASHLEN)) == NULL)
		err(1, NULL);
	while ((len = getline(&line, &size, fp)) != -1) {
		if (len > 0 && line[len - 1] == '\n')
			line[--len] = '\0';
		if (len == 0)
			continue;
		if (strncmp(line, "SHA256 (", 8) != 0 ||
		    (hex = strrchr(line, '=')) == NULL || hex[1] != ' ' ||
		    strlen(hex + 2) != HASHLEN * 2 || hex < line + 10 ||
		    strncmp(hex - 2, ") ", 2) != 0)
			errx(1, "%s: not a manifest line: %s", path, line);
		if (n == MAXHASHES)
			errx(1, "%s: more than %d entries", path, MAXHASHES);
		hex += 2;
		for (i = 0; i < HASHLEN; i++) {
			int hi = hexval(hex[i * 2]), lo = hexval(hex[i * 2 + 1]);

			if (hi == -1 || lo == -1)
				errx(1, "%s: bad hash: %s", path, line);
			buf[n * HASHLEN + i] = hi << 4 | lo;
		}
		n++;
	}
	if (ferror(fp))
		err(1, "%s", path);
	fclose(fp);
	if (n == 0)
		errx(1, "%s: empty manifest", path);
	for (done = 0; done < n; done += BATCH) {
		size_t now = n - done < BATCH ? n - done : BATCH;

		if (sysctl(mib, 3, NULL, NULL, buf + done * HASHLEN,
		    now * HASHLEN) == -1)
			err(1, "the kernel refused the hashes");
	}
	printf("%zu hashes given to the kernel\n", n);
	return (0);
}

static int
vexec_status(void)
{
	static const char *names[] = { "off", "report", "enforce" };
	int mode, count, denied;

	if (get_int(KERN_PUKARA_VEXEC_MODE, 0, 0, &mode) == -1 ||
	    get_int(KERN_PUKARA_VEXEC_COUNT, 0, 0, &count) == -1 ||
	    get_int(KERN_PUKARA_VEXEC_DENIED, 0, 0, &denied) == -1)
		err(1, "this kernel has no load-time verification");
	/* The kernel's count of refusals is unsigned. */
	printf("mode=%s hashes=%d refused=%u\n",
	    mode >= 0 && mode <= 2 ? names[mode] : "?", count,
	    (unsigned int)denied);
	return (0);
}

/*
 * For tests: ask the kernel to update a mounted file system with every
 * option it has but one, which takes that option off. At securelevel 2 the
 * kernel must refuse (EPERM) before it looks at the file system's own
 * arguments, which are zeros here. mount(8) cannot ask this of a file
 * system of memory.
 */
static int
try_mount_update(const char *path, const char *option)
{
	static char data[8192];
	struct statfs sf;
	int off;

	if (strcmp(option, "noexec") == 0)
		off = MNT_NOEXEC;
	else if (strcmp(option, "nosuid") == 0)
		off = MNT_NOSUID;
	else if (strcmp(option, "nodev") == 0)
		off = MNT_NODEV;
	else if (strcmp(option, "rdonly") == 0)
		off = MNT_RDONLY;
	else
		usage();
	if (statfs(path, &sf) == -1)
		err(1, "%s", path);
	if ((sf.f_flags & off) == 0)
		errx(1, "%s is mounted without %s", path, option);
	if (mount(sf.f_fstypename, sf.f_mntonname, MNT_UPDATE |
	    (sf.f_flags & (MNT_RDONLY | MNT_NOEXEC | MNT_NOSUID | MNT_NODEV |
	    MNT_NOATIME | MNT_ASYNC | MNT_SYNCHRONOUS | MNT_WXALLOWED) &
	    ~off), data) == -1) {
		printf("update refused: %s\n", strerror(errno));
		return (1);
	}
	printf("updated\n");
	return (0);
}

/*
 * For tests: ask the kernel for a new mount on path, read-only and with
 * noexec, nosuid and nodev, after a chroot to root if one is given (path
 * is then a path inside it). The file system's own arguments are zeros,
 * so nothing is ever mounted: what the test reads is which error comes.
 * EPERM is the kernel's refusal of the place; another error means that
 * the place was accepted and the file system's code then refused its
 * arguments.
 */
static int
try_mount_new(const char *path, const char *root)
{
	static char data[8192];

	if (root != NULL && (chroot(root) == -1 || chdir("/") == -1))
		err(1, "chroot %s", root);
	if (mount(MOUNT_FFS, path, MNT_RDONLY | MNT_NOEXEC | MNT_NOSUID |
	    MNT_NODEV, data) == -1) {
		printf("new mount refused: %s\n", strerror(errno));
		return (1);
	}
	printf("mounted\n");
	(void)unmount(path, MNT_FORCE);
	return (0);
}

/*
 * For tests: what a process can tell of what it was given at exec. Its
 * cell; whether it leads its session and its process group; the login
 * name of its session; whether descriptor 0 has an owner for SIGIO;
 * whether it has a controlling terminal; and which of the descriptors 0
 * to 63 are open.
 */
static int
self(void)
{
	const char *login;
	int cell, ctty, fd, n = 0;

	if (get_int(KERN_PUKARA_CELL, 0, 0, &cell) == -1)
		err(1, "this kernel has no cells");
	login = getlogin();
	/* /dev/tty opens only for a process with a controlling terminal. */
	if ((ctty = open("/dev/tty", O_RDWR | O_NOCTTY)) != -1)
		close(ctty);
	printf("cell=%d session=%s group=%s login=%s owner0=%s ctty=%s fds=",
	    cell,
	    getsid(0) == getpid() ? "own" : "other",
	    getpgrp() == getpid() ? "own" : "other",
	    login == NULL || *login == '\0' ? "none" : login,
	    fcntl(0, F_GETOWN) > 0 ? "set" : "none",
	    ctty != -1 ? "yes" : "no");
	for (fd = 0; fd < 64; fd++)
		if (fcntl(fd, F_GETFD) != -1)
			printf("%s%d", n++ ? "," : "", fd);
	printf("\n");
	return (0);
}

/*
 * For tests only: the kernel must refuse what this does. Like cell-exec,
 * but the process that enters the cell first makes a child that stays
 * outside (how "child"), or makes one and traces it (how "tracee"), or
 * traces a host process that is not its child (how "attach=pid": the
 * caller's own process, which is killed afterwards). The exec that enters
 * the cell must fail with EPERM; this then exits 126, and the child, which
 * only sleeps, ends with its parent or after a minute. How "none" holds
 * nothing and is the control: by the same steps the command runs in the
 * cell.
 *
 * Four more ways are for what the kernel does at the door (decision FS),
 * and leave undone what cell-exec does itself. "nosession" starts no
 * session, and "leader" makes the process the leader of a process group
 * in its parent's session (that one the kernel refuses). "fds" starts a
 * session, and keeps /dev/null open as descriptor 5 and event queues, each
 * with a filter on the parent process, as descriptors 6 and 0. "sigio"
 * makes descriptor 0 a socket whose SIGIO goes to the parent process.
 * "ctty" starts a session and makes a new pseudo-terminal its controlling
 * terminal, kept open as descriptors above 2 only (both sides: closing
 * the controlling side would hang the session up): a session with a
 * terminal is not "alone", so the kernel refuses that one too, though no
 * terminal is among descriptors 0 to 2 for decision GN's test to find.
 * "ktrace=pid:file:wait" sets a trace of system calls, which children
 * inherit, on the host process pid, into the new file, and goes on once a
 * file named wait exists (decision GE: the kernel ends that trace as the
 * process enters). "ktracefd=pid:file:wait" has a helper process set that
 * trace, waits for the helper's end, and keeps the file open for reading
 * as descriptor 0 (decision GL: the kernel ends every trace into a file
 * the process keeps). For these, "host" in the place of "cell" means: ask
 * for no cell, which is the control.
 */
static __dead void
cell_exec_holding(int argc, char **argv)
{
	int cell, child, own, status, tracee;
	int session = 1, leader = 0, fds = 0, sigio = 0, ctty = 0, kq, sv[2];
	const char *ptname;
	char *ktfile = NULL, *ktwait = NULL, *ktspec = NULL;
	pid_t ktpid = -1, helper;
	int kthelper = 0;
	struct stat sb;
	struct kevent kev;
	uid_t uid;
	gid_t gid;
	pid_t pid = -1;

	if (argc < 6)
		usage();
	if (strcmp(argv[1], "none") == 0)
		child = 0, tracee = 0;
	else if (strcmp(argv[1], "child") == 0)
		child = 1, tracee = 0;
	else if (strcmp(argv[1], "tracee") == 0)
		child = 1, tracee = 1;
	else if (strncmp(argv[1], "attach=", 7) == 0) {
		child = 0, tracee = 1;
		pid = number(argv[1] + 7, 2, INT_MAX, "pid");
	} else if (strcmp(argv[1], "nosession") == 0)
		child = 0, tracee = 0, session = 0;
	else if (strcmp(argv[1], "leader") == 0)
		child = 0, tracee = 0, session = 0, leader = 1;
	else if (strcmp(argv[1], "fds") == 0)
		child = 0, tracee = 0, fds = 1;
	else if (strcmp(argv[1], "sigio") == 0)
		child = 0, tracee = 0, sigio = 1;
	else if (strcmp(argv[1], "ctty") == 0)
		child = 0, tracee = 0, ctty = 1;
	else if (strncmp(argv[1], "ktrace=", 7) == 0 ||
	    strncmp(argv[1], "ktracefd=", 9) == 0) {
		child = 0, tracee = 0;
		kthelper = argv[1][6] == 'f';
		ktspec = strchr(argv[1], '=') + 1;
		if ((ktfile = strchr(ktspec, ':')) == NULL)
			usage();
		*ktfile++ = '\0';
		if ((ktwait = strchr(ktfile, ':')) == NULL)
			usage();
		*ktwait++ = '\0';
		ktpid = number(ktspec, 2, INT_MAX, "pid");
	} else
		usage();
	if (strcmp(argv[2], "cell") == 0)
		cell = 1;
	else if (strcmp(argv[2], "host") == 0)
		cell = 0;
	else
		usage();
	uid = number(argv[3], 1, UID_MAX - 1, "uid");
	gid = number(argv[4], 1, GID_MAX - 1, "gid");
	if (argv[5][0] != '/')
		errx(2, "the command must be an absolute path");

	if (get_int(KERN_PUKARA_CELL, 0, 0, &own) == -1)
		err(1, "this kernel has no cells");
	if (own != 0)
		errx(1, "already in cell %d", own);
	/*
	 * First of all: OpenBSD lets a process name as the owner for SIGIO
	 * only a process of its own session, and the session started next
	 * leaves the parent's. And as root: the parent is root's.
	 */
	if (sigio) {
		if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == -1)
			err(1, "socketpair");
		if (fcntl(sv[0], F_SETOWN, getppid()) == -1)
			err(1, "F_SETOWN");
		if (dup2(sv[0], 0) == -1)
			err(1, "dup2");
		close(sv[0]);
		close(sv[1]);
	}
	if (ktfile != NULL) {
		if ((kq = open(ktfile, O_WRONLY | O_CREAT | O_EXCL, 0600)) == -1)
			err(1, "%s", ktfile);
		close(kq);
		if (kthelper) {
			/*
			 * Another process sets the trace and is gone before
			 * this one enters (a process with a child does not
			 * enter); this one only keeps the file.
			 */
			switch (helper = fork()) {
			case -1:
				err(1, "fork");
			case 0:
				if (ktrace(ktfile, KTROP_SET, KTRFAC_SYSCALL |
				    KTRFAC_INHERIT, ktpid) == -1)
					err(1, "ktrace of process %d",
					    (int)ktpid);
				_exit(0);
			}
			while (waitpid(helper, &status, 0) == -1)
				if (errno != EINTR)
					err(1, "waitpid");
			if (!WIFEXITED(status) || WEXITSTATUS(status) != 0)
				errx(1, "the helper could not set the trace");
			if ((kq = open(ktfile, O_RDONLY)) == -1 ||
			    dup2(kq, 0) == -1)
				err(1, "%s as descriptor 0", ktfile);
			close(kq);
		} else if (ktrace(ktfile, KTROP_SET, KTRFAC_SYSCALL |
		    KTRFAC_INHERIT, ktpid) == -1)
			err(1, "ktrace of process %d", (int)ktpid);
		for (own = 0; stat(ktwait, &sb) == -1; own++) {
			if (own >= 1200)
				errx(1, "%s did not appear", ktwait);
			usleep(100000);
		}
	}
	if (session)
		new_session();
	if (leader && setpgid(0, 0) == -1)
		err(1, "setpgid");
	if (child) {
		switch (pid = fork()) {
		case -1:
			err(1, "fork");
		case 0:
			/*
			 * The host process that is held. It keeps none of
			 * the launcher's descriptors, so nobody waits for
			 * it.
			 */
			(void)closefrom(0);
			sleep(20);
			_exit(0);
		}
	}
	if (tracee) {
		if (ptrace(PT_ATTACH, pid, NULL, 0) == -1)
			err(1, "attach to process %d", (int)pid);
		if (waitpid(pid, &status, 0) == -1)
			err(1, "waitpid");
	}
	if (cell)
		(void)cell_new();
	drop_to(uid, gid);
	if (closefrom(3) == -1 && errno != EBADF)
		warn("closefrom");
	if (ctty) {
		/* Two descriptors above 2: the two sides of a new terminal. */
		if ((kq = posix_openpt(O_RDWR | O_NOCTTY)) == -1)
			err(1, "posix_openpt");
		if (grantpt(kq) == -1 || unlockpt(kq) == -1 ||
		    (ptname = ptsname(kq)) == NULL)
			err(1, "the new terminal");
		if ((own = open(ptname, O_RDWR | O_NOCTTY)) == -1)
			err(1, "%s", ptname);
		if (kq <= STDERR_FILENO || own <= STDERR_FILENO)
			errx(1, "the new terminal is descriptor %d and %d",
			    kq, own);
		if (ioctl(own, TIOCSCTTY, NULL) == -1)
			err(1, "cannot take the new terminal");
	}
	if (fds) {
		if (open("/dev/null", O_RDONLY) != 3 || dup2(3, 5) == -1)
			err(1, "descriptor 5");
		close(3);
		for (own = 0; own < 2; own++) {
			if ((kq = kqueue()) == -1)
				err(1, "kqueue");
			EV_SET(&kev, getppid(), EVFILT_PROC, EV_ADD, NOTE_EXIT,
			    0, NULL);
			if (kevent(kq, &kev, 1, NULL, 0, NULL) == -1)
				err(1, "kevent");
			if (dup2(kq, own == 0 ? 6 : 0) == -1)
				err(1, "dup2");
			close(kq);
		}
	}
	execv(argv[5], argv + 5);
	status = errno;
	/* Refused, as it must be: let the held process go before saying so. */
	if (pid != -1)
		kill(pid, SIGKILL);
	errno = status;
	err(126, "exec %s", argv[5]);
}

/*
 * For tests only: a process that was given a cell and has not entered it.
 * "fork": it asks for a cell and then forks, which the kernel must refuse;
 * a fork before it asks is the control. "kill": a child asks for a cell
 * and says which; this process, the host, kills that cell; then the child
 * goes on to the exec that enters, as user uid and group gid. It must
 * enter and die of SIGKILL before the command, cell-self, prints anything.
 * Just before the exec the child says that it got that far, so that a
 * kernel that killed it at once, while it waited, does not pass for one
 * that kills it at the entry. "nokill" is the control: no kill, and the
 * command prints the number. "renew": as "kill", but the child then asks
 * for another cell, which the kernel must refuse (the mark of the kill
 * stays); "renew-nokill" is its control, and the second number is higher.
 * "thread": a process with a second thread asks, and is refused, since
 * that thread could be in the middle of a fork; a child with one thread
 * asks first, the control.
 */
static void *
only_sleep(void *arg)
{
	(void)arg;
	for (;;)
		pause();
	return (NULL);
}

static int
try_pending(const char *how, uid_t uid, gid_t gid, const char *self_path)
{
	int cell, again[2], signalled, status, reached, up[2], down[2];
	int renew = strncmp(how, "renew", 5) == 0;
	pthread_t thread;
	pid_t pid;
	char c = 0;

	if (strcmp(how, "thread") == 0) {
		switch (pid = fork()) {
		case -1:
			err(1, "fork");
		case 0:
			printf("asking with one thread: cell %d given\n",
			    cell_new());
			fflush(stdout);
			_exit(0);
		}
		while (waitpid(pid, &status, 0) == -1)
			if (errno != EINTR)
				err(1, "waitpid");
		if ((errno = pthread_create(&thread, NULL, only_sleep,
		    NULL)) != 0)
			err(1, "pthread_create");
		if (get_int(KERN_PUKARA_CELLNEW, 0, 0, &cell) == -1)
			printf("asking with two threads: %s\n",
			    strerror(errno));
		else
			printf("asking with two threads: cell %d given\n",
			    cell);
		fflush(stdout);
		_exit(0);
	}

	if (strcmp(how, "fork") == 0) {
		switch (pid = fork()) {
		case -1:
			err(1, "control: fork before asking");
		case 0:
			_exit(0);
		}
		while (waitpid(pid, &status, 0) == -1)
			if (errno != EINTR)
				err(1, "waitpid");
		cell = cell_new();
		switch (pid = fork()) {
		case -1:
			printf("fork after asking: %s\n", strerror(errno));
			return (0);
		case 0:
			if (get_int(KERN_PUKARA_CELL, 0, 0, &cell) == -1)
				cell = -1;
			printf("fork after asking: a child, in cell %d\n",
			    cell);
			fflush(stdout);
			_exit(0);
		}
		while (waitpid(pid, &status, 0) == -1)
			if (errno != EINTR)
				err(1, "waitpid");
		return (1);
	}
	if (strcmp(how, "kill") != 0 && strcmp(how, "nokill") != 0 &&
	    strcmp(how, "renew") != 0 && strcmp(how, "renew-nokill") != 0)
		usage();
	if (self_path[0] != '/')
		errx(2, "try-pending needs this tool called by its full path");
	if (pipe(up) == -1 || pipe(down) == -1)
		err(1, "pipe");
	switch (pid = fork()) {
	case -1:
		err(1, "fork");
	case 0:
		close(up[0]);
		close(down[1]);
		if (setsid() == -1)
			err(1, "setsid");
		cell = cell_new();
		if (write(up[1], &cell, sizeof(cell)) != sizeof(cell))
			err(1, "write");
		if (read(down[0], &c, 1) != 1)
			errx(1, "the host did not say to go on");
		if (renew) {
			again[0] = 0;
			if (get_int(KERN_PUKARA_CELLNEW, 0, 0, &again[1]) == -1)
				again[0] = errno;
			if (write(up[1], again, sizeof(again)) != sizeof(again))
				err(1, "write");
			_exit(0);
		}
		drop_to(uid, gid);
		if (write(up[1], &c, 1) != 1)
			err(1, "write");
		execl(self_path, "pukara-kctl", "cell-self", (char *)NULL);
		err(126, "exec %s", self_path);
	}
	close(up[1]);
	close(down[0]);
	if (read(up[0], &cell, sizeof(cell)) != sizeof(cell))
		errx(1, "the child did not say which cell it was given");
	if (strcmp(how, "kill") == 0 || strcmp(how, "renew") == 0) {
		if (set_int(KERN_PUKARA_CELLKILL, cell, &signalled) == -1)
			err(1, "cannot kill cell %d", cell);
		printf("cell %d killed before the entry, %d signalled\n",
		    cell, signalled);
	} else
		printf("cell %d given\n", cell);
	fflush(stdout);
	if (write(down[1], &c, 1) != 1)
		err(1, "write");
	if (renew) {
		if (read(up[0], again, sizeof(again)) != sizeof(again))
			errx(1, "the child did not say what it was answered");
		if (again[0] != 0)
			printf("asking again: %s\n", strerror(again[0]));
		else
			printf("asking again: cell %d given\n", again[1]);
		while (waitpid(pid, &status, 0) == -1)
			if (errno != EINTR)
				err(1, "waitpid");
		return (0);
	}
	reached = read(up[0], &c, 1) == 1;
	while (waitpid(pid, &status, 0) == -1)
		if (errno != EINTR)
			err(1, "waitpid");
	printf("the process: %s its exec, then ", reached ? "reached" :
	    "did not reach");
	if (WIFSIGNALED(status))
		printf("killed by signal %d\n", WTERMSIG(status));
	else
		printf("exit %d\n", WEXITSTATUS(status));
	return (0);
}

/*
 * For tests only: what the kernel answers about a process ID, one line a
 * request. From inside a cell the answers for a process outside it must be
 * those for a process ID that is not in use. Nothing here changes the
 * target unless the kernel allows a request it must refuse; ktrace, which
 * a user may set on its own process outside a cell, is cleared again.
 */
static void
answer(const char *what, int failed)
{
	printf("%s: %s\n", what, failed ? strerror(errno) : "allowed");
}

static int
try_answers(pid_t pid)
{
	struct ptrace_io_desc io;
	struct ptrace_state state;
	char file[] = "/tmp/pkr-answers.XXXXXXXXXX";
	char byte;
	int fds[2], fd, r;

	/*
	 * OpenBSD gives out process IDs at random, so the ID a test took as
	 * unused can be the one this process was given. Then the answers
	 * below are about this process, and the test must know.
	 */
	if (pid == getpid())
		printf("note: %ld is this process's own ID\n", (long)pid);
	answer("ptrace continue", ptrace(PT_CONTINUE, pid, (caddr_t)1, 0) == -1);
	answer("ptrace detach", ptrace(PT_DETACH, pid, (caddr_t)1, 0) == -1);
	io.piod_op = PIOD_READ_D;
	io.piod_offs = (void *)(long)4096;
	io.piod_addr = &byte;
	io.piod_len = 1;
	answer("ptrace read memory", ptrace(PT_IO, pid, (caddr_t)&io, 0) == -1);
	answer("ptrace state", ptrace(PT_GET_PROCESS_STATE, pid,
	    (caddr_t)&state, sizeof(state)) == -1);
	/* A bad signal number: EINVAL must not come before "no such process". */
	answer("ptrace continue, bad signal",
	    ptrace(PT_CONTINUE, pid, (caddr_t)1, 100000) == -1);

	if (pipe(fds) == -1)
		err(1, "pipe");
	answer("SIGIO owner", fcntl(fds[0], F_SETOWN, pid) == -1);
	close(fds[0]);
	close(fds[1]);

	if ((fd = mkstemp(file)) == -1)
		err(1, "mkstemp");
	close(fd);
	r = ktrace(file, KTROP_SET, KTRFAC_SYSCALL, pid);
	answer("ktrace", r == -1);
	if (r == 0)
		(void)ktrace(file, KTROP_CLEAR, KTRFAC_SYSCALL, pid);
	unlink(file);
	return (0);
}

/*
 * For tests only: make threads until the kernel refuses one, at most n,
 * and say how many were made and why it stopped. Each thread only waits.
 */
static void *
thread_waits(void *arg)
{
	(void)arg;
	for (;;)
		pause();
	return (NULL);
}

static int
try_threads(int n)
{
	pthread_attr_t attr;
	pthread_t thread;
	int made, error = 0;

	if (pthread_attr_init(&attr) != 0 ||
	    pthread_attr_setstacksize(&attr, 64 * 1024) != 0)
		errx(1, "pthread_attr");
	for (made = 0; made < n; made++)
		if ((error = pthread_create(&thread, &attr, thread_waits,
		    NULL)) != 0)
			break;
	printf("threads made: %d of %d%s%s\n", made, n,
	    error ? ", then: " : "", error ? strerror(error) : "");
	fflush(stdout);
	_exit(0);
}

/* For tests: does the kernel let us trace that process? */
static int
try_attach(pid_t pid)
{
	int status;

	if (ptrace(PT_ATTACH, pid, NULL, 0) == -1) {
		printf("attach refused: %s\n", strerror(errno));
		return (1);
	}
	waitpid(pid, &status, 0);
	ptrace(PT_DETACH, pid, (caddr_t)1, 0);
	printf("attached\n");
	return (0);
}

/*
 * For tests: map a file without asking for execution, then ask for it.
 * Under enforced verification the host context must be refused.
 */
static int
try_mprotect_exec(const char *path)
{
	void *p;
	int fd;

	if ((fd = open(path, O_RDONLY)) == -1)
		err(1, "%s", path);
	p = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE, fd, 0);
	if (p == MAP_FAILED)
		err(1, "mmap");
	if (mprotect(p, 4096, PROT_READ | PROT_EXEC) == -1) {
		printf("mprotect refused: %s\n", strerror(errno));
		return (1);
	}
	printf("mprotect allowed\n");
	return (0);
}

/* For tests: map a file as code, which is what the run-time linker does. */
static int
try_mmap_exec(const char *path)
{
	void *p;
	int fd;

	if ((fd = open(path, O_RDONLY)) == -1)
		err(1, "%s", path);
	p = mmap(NULL, 4096, PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0);
	if (p == MAP_FAILED) {
		printf("mmap refused: %s\n", strerror(errno));
		return (1);
	}
	printf("mmap allowed\n");
	return (0);
}

/*
 * For tests only: overwrite the first FIND in FILE with REPLACE, which has
 * the same length, in place, and print the offset. It is how a test
 * rewrites the store under a file system (an image file) without changing
 * any inode in it.
 */
static int
try_swap(const char *path, const char *find, const char *replace)
{
	struct stat st;
	char *p, *q;
	size_t n = strlen(find);
	int fd;

	if (n == 0 || strlen(replace) != n)
		errx(2, "find and replace must have the same length");
	if ((fd = open(path, O_RDWR)) == -1)
		err(1, "%s", path);
	if (fstat(fd, &st) == -1)
		err(1, "fstat");
	p = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
	if (p == MAP_FAILED)
		err(1, "mmap");
	if ((q = memmem(p, st.st_size, find, n)) == NULL)
		errx(1, "%s: no \"%s\"", path, find);
	if (pwrite(fd, replace, n, q - p) != (ssize_t)n)
		err(1, "pwrite");
	if (fsync(fd) == -1)
		err(1, "fsync");
	printf("%lld\n", (long long)(q - p));
	return (0);
}

static volatile sig_atomic_t mapwrite_go, mapwrite_stop;

static void
mapwrite_usr1(int sig)
{
	(void)sig;
	mapwrite_go = 1;
}

static void
mapwrite_term(int sig)
{
	(void)sig;
	mapwrite_stop = 1;
}

/*
 * For tests only: map FILE shared and writable, close the descriptor, and
 * keep the mapping. On SIGUSR1, replace the first FIND in the mapping with
 * REPLACE, which has the same length. SIGTERM ends it. Prints "mapped",
 * then "written at OFFSET" or "not found". It is run in a cell, where
 * load-time verification checks nothing: it is the writer whose changes
 * the kernel does not see as writes.
 */
static int
try_mapwrite(const char *path, const char *find, const char *replace)
{
	struct stat st;
	sigset_t mask, old;
	char *p, *q;
	size_t n = strlen(find);
	int fd;

	if (n == 0 || strlen(replace) != n)
		errx(2, "find and replace must have the same length");
	if ((fd = open(path, O_RDWR)) == -1)
		err(1, "%s", path);
	if (fstat(fd, &st) == -1)
		err(1, "fstat");
	p = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (p == MAP_FAILED)
		err(1, "mmap");
	close(fd);
	signal(SIGUSR1, mapwrite_usr1);
	signal(SIGTERM, mapwrite_term);
	sigemptyset(&mask);
	sigaddset(&mask, SIGUSR1);
	sigaddset(&mask, SIGTERM);
	sigprocmask(SIG_BLOCK, &mask, &old);
	printf("mapped\n");
	fflush(stdout);
	while (!mapwrite_stop) {
		while (!mapwrite_go && !mapwrite_stop)
			sigsuspend(&old);
		if (!mapwrite_go)
			break;
		mapwrite_go = 0;
		if ((q = memmem(p, st.st_size, find, n)) == NULL)
			printf("not found\n");
		else {
			memcpy(q, replace, n);
			printf("written at %lld\n", (long long)(q - p));
		}
		fflush(stdout);
	}
	return (0);
}

int
main(int argc, char **argv)
{
	const char *cmd;
	int value;

	if (argc < 2)
		usage();
	cmd = argv[1];
	if (strcmp(cmd, "cell-exec") == 0)
		cell_exec(argc - 1, argv + 1);
	if (strcmp(cmd, "take-tty") == 0 && argc >= 3)
		take_tty(argc - 2, argv + 2);
	if (strcmp(cmd, "cell-exec-unchecked") == 0)
		cell_exec_unchecked(argc - 1, argv + 1);
	if (strcmp(cmd, "as-user") == 0)
		as_user(argc - 1, argv + 1);
	if (strcmp(cmd, "cell-exec-holding") == 0)
		cell_exec_holding(argc - 1, argv + 1);
	if (strcmp(cmd, "self") == 0)
		return (self());
	if (strcmp(cmd, "try-pending") == 0) {
		if (argc != 5)
			usage();
		return (try_pending(argv[2],
		    number(argv[3], 1, UID_MAX - 1, "uid"),
		    number(argv[4], 1, GID_MAX - 1, "gid"), argv[0]));
	}
	if (strcmp(cmd, "try-mount-new") == 0) {
		if (argc != 3 && argc != 4)
			usage();
		return (try_mount_new(argv[2], argc == 4 ? argv[3] : NULL));
	}
	if (strcmp(cmd, "try-mount-update") == 0) {
		if (argc != 4)
			usage();
		return (try_mount_update(argv[2], argv[3]));
	}
	if (strcmp(cmd, "cell-self") == 0) {
		if (get_int(KERN_PUKARA_CELL, 0, 0, &value) == -1)
			err(1, "this kernel has no cells");
		printf("%d\n", value);
		return (0);
	}
	if (strcmp(cmd, "cell-of") == 0 && argc == 3) {
		if (get_int(KERN_PUKARA_CELLOF,
		    number(argv[2], 1, INT_MAX, "pid"), 1, &value) == -1)
			err(1, "pid %s", argv[2]);
		printf("%d\n", value);
		return (0);
	}
	if (strcmp(cmd, "cell-count") == 0 && argc == 3) {
		printf("%d\n", cell_count(number(argv[2], 1, INT_MAX, "cell")));
		return (0);
	}
	if (strcmp(cmd, "cell-kill") == 0 && argc == 3)
		return (cell_kill(number(argv[2], 1, INT_MAX, "cell")));
	if (strcmp(cmd, "cell-kill-once") == 0 && argc == 3) {
		/* For tests: one request to the kernel, not repeated. */
		if (set_int(KERN_PUKARA_CELLKILL,
		    number(argv[2], 1, INT_MAX, "cell"), &value) == -1)
			err(1, "cannot kill cell %s", argv[2]);
		printf("%d\n", value);
		return (0);
	}
	if (strcmp(cmd, "cell-maxproc") == 0 && argc <= 3) {
		if (argc == 3 && set_int(KERN_PUKARA_CELLMAXPROC,
		    number(argv[2], 1, INT_MAX, "n"), NULL) == -1)
			err(1, "cannot set the cap (it can only be lowered)");
		if (get_int(KERN_PUKARA_CELLMAXPROC, 0, 0, &value) == -1)
			err(1, "this kernel has no cells");
		printf("%d\n", value);
		return (0);
	}
	if (strcmp(cmd, "vexec-add") == 0 && argc == 3)
		return (vexec_add(argv[2]));
	if (strcmp(cmd, "vexec-mode") == 0 && argc == 3) {
		if (strcmp(argv[2], "report") == 0)
			value = 1;
		else if (strcmp(argv[2], "enforce") == 0)
			value = 2;
		else
			usage();
		if (set_int(KERN_PUKARA_VEXEC_MODE, value, NULL) == -1)
			err(1, "cannot set the mode (it only rises)");
		return (vexec_status());
	}
	if (strcmp(cmd, "vexec-hashed") == 0 && argc == 2) {
		/* Files the kernel hashed in full since boot (for tests). */
		if (get_int(KERN_PUKARA_VEXEC_HASHED, 0, 0, &value) == -1)
			err(1, "this kernel does not count the files it hashes");
		printf("%u\n", (unsigned int)value);
		return (0);
	}
	if (strcmp(cmd, "vexec-status") == 0)
		return (vexec_status());
	if (strcmp(cmd, "session") == 0) {
		/* For tests: this process's session ID. */
		printf("%d\n", (int)getsid(0));
		return (0);
	}
	if (strcmp(cmd, "try-attach") == 0 && argc == 3)
		return (try_attach(number(argv[2], 1, INT_MAX, "pid")));
	if (strcmp(cmd, "try-mprotect-exec") == 0 && argc == 3)
		return (try_mprotect_exec(argv[2]));
	if (strcmp(cmd, "try-mmap-exec") == 0 && argc == 3)
		return (try_mmap_exec(argv[2]));
	if (strcmp(cmd, "try-answers") == 0 && argc == 3)
		return (try_answers(number(argv[2], 1, INT_MAX, "pid")));
	if (strcmp(cmd, "try-threads") == 0 && argc == 3)
		return (try_threads(number(argv[2], 1, 100000, "n")));
	if (strcmp(cmd, "try-swap") == 0 && argc == 5)
		return (try_swap(argv[2], argv[3], argv[4]));
	if (strcmp(cmd, "try-mapwrite") == 0 && argc == 5)
		return (try_mapwrite(argv[2], argv[3], argv[4]));
	usage();
}
