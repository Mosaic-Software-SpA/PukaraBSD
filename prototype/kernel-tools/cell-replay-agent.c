/*
 * cell-replay-agent: one process of a run that cell-replay.pl plays against
 * the kernel (docs/specs/cell-model/replay/README.md).
 *
 * It knows nothing of the cell model. It reads one request a line from
 * descriptor 0, a socket to the test, makes the system call the line names,
 * and answers one line: "ok ..." or "err ENAME". What to ask, and what the
 * answer must be, is the test's business.
 *
 *	cell-replay-agent agent SOCKET NAME		connect to SOCKET first
 *	cell-replay-agent agent SOCKET NAME again	after its own exec
 *
 * Descriptor 0 is the socket to the test. Nothing else is open at the
 * start: 1, 2 and 5 are where the test has descriptors opened.
 *
 * A test tool: it is not part of the release.
 */

#include <sys/types.h>
#include <sys/event.h>
#include <sys/ioctl.h>
#include <sys/ktrace.h>
#include <sys/ptrace.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>

#define MAXTOK	48

static char *self, *sockpath, *name;

static const char *
ename(int e)
{
	static char buf[24];

	switch (e) {
	case EPERM:	return "EPERM";
	case ENOENT:	return "ENOENT";
	case ESRCH:	return "ESRCH";
	case EINTR:	return "EINTR";
	case EIO:	return "EIO";
	case EBADF:	return "EBADF";
	case ECHILD:	return "ECHILD";
	case EAGAIN:	return "EAGAIN";
	case ENOMEM:	return "ENOMEM";
	case EACCES:	return "EACCES";
	case EBUSY:	return "EBUSY";
	case EEXIST:	return "EEXIST";
	case EINVAL:	return "EINVAL";
	case ENOTTY:	return "ENOTTY";
	case ENOSPC:	return "ENOSPC";
	case ECANCELED:	return "ECANCELED";
	case ENOTSUP:	return "ENOTSUP";
	}
	snprintf(buf, sizeof(buf), "E%d", e);
	return buf;
}

static void
say(const char *fmt, ...)
{
	char buf[2048];
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(buf, sizeof(buf) - 1, fmt, ap);
	va_end(ap);
	if (n < 0 || n > (int)sizeof(buf) - 2)
		n = sizeof(buf) - 2;
	buf[n++] = '\n';
	if (write(0, buf, n) != n)
		_exit(3);
}

static void
fail(void)
{
	say("err %s", ename(errno));
}

static void
done(int r)
{
	if (r == -1)
		fail();
	else
		say("ok");
}

/* The socket to the test becomes descriptor 0. */
static void
connect_test(void)
{
	struct sockaddr_un sun;
	int s;

	memset(&sun, 0, sizeof(sun));
	sun.sun_family = AF_UNIX;
	strlcpy(sun.sun_path, sockpath, sizeof(sun.sun_path));
	if ((s = socket(AF_UNIX, SOCK_STREAM, 0)) == -1)
		_exit(4);
	if (connect(s, (struct sockaddr *)&sun, sizeof(sun)) == -1)
		_exit(5);
	if (s != 0) {
		if (dup2(s, 0) == -1)
			_exit(6);
		close(s);
	}
}

/* One line, read a byte at a time: nothing of the next line is taken. */
static int
get_line(char *buf, size_t size)
{
	size_t n = 0;
	ssize_t r;
	char c;

	for (;;) {
		r = read(0, &c, 1);
		if (r == -1 && errno == EINTR)
			continue;
		if (r <= 0)
			return -1;
		if (c == '\n')
			break;
		if (n < size - 1)
			buf[n++] = c;
	}
	buf[n] = '\0';
	return 0;
}

static void *
sleeper(void *arg)
{
	(void)arg;
	for (;;)
		pause();
	return NULL;
}

/* A new descriptor moved to the number the test asked for. */
static void
place(int fd, int want)
{
	if (fd == -1) {
		fail();
		return;
	}
	if (fd != want) {
		if (dup2(fd, want) == -1) {
			fail();
			close(fd);
			return;
		}
		close(fd);
	}
	say("ok");
}

static long
num(const char *s)
{
	return strtol(s, NULL, 10);
}

int
main(int argc, char **argv)
{
	char line[1024], out[1536], *tok[MAXTOK], *p;
	int ntok, i, r, st, fd, mib[12], value;
	gid_t groups[NGROUPS_MAX];
	struct kinfo_proc kp;
	struct kevent kev;
	struct stat sb;
	pthread_t thread;
	uid_t ru, eu, su;
	gid_t rg, eg, sg;
	size_t len;
	pid_t pid;

	if (argc < 4 || strcmp(argv[1], "agent") != 0) {
		fprintf(stderr, "usage: cell-replay-agent agent SOCKET NAME\n");
		return 2;
	}
	signal(SIGPIPE, SIG_IGN);
	self = argv[0];
	sockpath = argv[2];
	name = argv[3];
	if (argc == 4) {
		close(0);
		connect_test();
		close(1);
		close(2);
		closefrom(3);
	}
	say("hello %s %ld", name, (long)getpid());

	for (;;) {
		if (get_line(line, sizeof(line)) == -1)
			_exit(0);
		ntok = 0;
		for (p = strtok(line, " "); p != NULL && ntok < MAXTOK - 1;
		    p = strtok(NULL, " "))
			tok[ntok++] = p;
		tok[ntok] = NULL;
		if (ntok == 0)
			continue;
#define IS(s, n)	(strcmp(tok[0], s) == 0 && ntok >= (n) + 1)

		if (IS("fork", 1)) {
			pid = fork();
			if (pid == -1)
				fail();
			else if (pid == 0) {
				if ((name = strdup(tok[1])) == NULL)
					_exit(7);
				close(0);
				connect_test();
				say("hello %s %ld", name, (long)getpid());
			} else
				say("ok %ld", (long)pid);
		} else if (IS("exec", 0)) {
			char *av[] = { self, "agent", sockpath, name, "again",
			    NULL };
			execv(self, av);
			fail();
		} else if (IS("thread", 0)) {
			r = pthread_create(&thread, NULL, sleeper, NULL);
			if (r != 0)
				say("err %s", ename(r));
			else
				say("ok");
		} else if (IS("exit", 0)) {
			_exit(0);
		} else if (IS("reap", 0)) {
			/*
			 * Children that ended, and traced ones that stopped:
			 * those go on, with no signal.
			 */
			len = strlcpy(out, "ok", sizeof(out));
			while ((pid = waitpid(-1, &st, WNOHANG)) > 0) {
				if (WIFSTOPPED(st)) {
					r = ptrace(PT_CONTINUE, pid,
					    (caddr_t)1, 0);
					snprintf(out + len, sizeof(out) - len,
					    " %ld:stopped:%d:%s", (long)pid,
					    WSTOPSIG(st),
					    r == -1 ? ename(errno) : "ok");
				} else if (WIFSIGNALED(st))
					snprintf(out + len, sizeof(out) - len,
					    " %ld:signaled:%d", (long)pid,
					    WTERMSIG(st));
				else
					snprintf(out + len, sizeof(out) - len,
					    " %ld:exited:%d", (long)pid,
					    WEXITSTATUS(st));
				len = strlen(out);
				if (len > sizeof(out) - 64)
					break;
			}
			say("%s", out);
		} else if (IS("kill", 2)) {
			done(kill(num(tok[1]), num(tok[2])));
		} else if (IS("setresuid", 3)) {
			done(setresuid(num(tok[1]), num(tok[2]), num(tok[3])));
		} else if (IS("setresgid", 3)) {
			done(setresgid(num(tok[1]), num(tok[2]), num(tok[3])));
		} else if (IS("setgroups", 0)) {
			for (i = 1; i < ntok && i <= NGROUPS_MAX; i++)
				groups[i - 1] = num(tok[i]);
			done(setgroups(i - 1, groups));
		} else if (IS("setsid", 0)) {
			done(setsid() == -1 ? -1 : 0);
		} else if (IS("ids", 0)) {
			if (getresuid(&ru, &eu, &su) == -1 ||
			    getresgid(&rg, &eg, &sg) == -1 ||
			    (r = getgroups(NGROUPS_MAX, groups)) == -1) {
				fail();
				continue;
			}
			snprintf(out, sizeof(out),
			    "ok %u %u %u %u %u %u %ld %ld %ld %d", ru, eu, su,
			    rg, eg, sg, (long)getsid(0), (long)getpgrp(),
			    (long)getppid(), r);
			for (i = 0; i < r; i++) {
				len = strlen(out);
				snprintf(out + len, sizeof(out) - len, " %u",
				    groups[i]);
			}
			say("%s", out);
		} else if (IS("sysctlget", 1)) {
			for (i = 1; i < ntok && i <= 12; i++)
				mib[i - 1] = num(tok[i]);
			len = sizeof(value);
			if (sysctl(mib, i - 1, &value, &len, NULL, 0) == -1)
				fail();
			else
				say("ok %d", value);
		} else if (IS("sysctlset", 2)) {
			value = num(tok[1]);
			for (i = 2; i < ntok && i <= 13; i++)
				mib[i - 2] = num(tok[i]);
			done(sysctl(mib, i - 2, NULL, NULL, &value,
			    sizeof(value)));
		} else if (IS("procinfo", 1)) {
			mib[0] = CTL_KERN;
			mib[1] = KERN_PROC;
			mib[2] = KERN_PROC_PID;
			mib[3] = num(tok[1]);
			mib[4] = sizeof(kp);
			mib[5] = 1;
			len = sizeof(kp);
			if (sysctl(mib, 6, &kp, &len, NULL, 0) == -1)
				fail();
			else if (len < sizeof(kp) || kp.p_pid != mib[3])
				say("err ESRCH");
			else
				say("ok %ld %ld %ld", (long)kp.p_ppid,
				    (long)kp.p_sid, (long)kp.p__pgid);
		} else if (IS("ptrace", 3)) {
			pid = num(tok[2]);
			if (strcmp(tok[1], "attach") == 0)
				r = ptrace(PT_ATTACH, pid, 0, 0);
			else if (strcmp(tok[1], "detach") == 0)
				r = ptrace(PT_DETACH, pid, (caddr_t)1,
				    num(tok[3]));
			else if (strcmp(tok[1], "cont") == 0)
				r = ptrace(PT_CONTINUE, pid, (caddr_t)1,
				    num(tok[3]));
			else {
				say("err EBADREQ");
				continue;
			}
			done(r);
		} else if (IS("ktrace", 3)) {
			done(ktrace(tok[3], strcmp(tok[1], "set") == 0 ?
			    KTROP_SET : KTROP_CLEAR, KTRFAC_SYSCALL,
			    num(tok[2])));
		} else if (IS("open", 2)) {
			fd = num(tok[2]);
			if (strcmp(tok[1], "sock") == 0)
				place(socket(AF_UNIX, SOCK_DGRAM, 0), fd);
			else if (strcmp(tok[1], "kq") == 0)
				place(kqueue(), fd);
			else if (strcmp(tok[1], "file") == 0 && ntok >= 4)
				place(open(tok[3], O_WRONLY | O_APPEND), fd);
			else if (strcmp(tok[1], "tty") == 0 && ntok >= 4)
				place(open(tok[3], O_RDWR | O_NOCTTY), fd);
			else
				say("err EBADREQ");
		} else if (IS("close", 1)) {
			done(close(num(tok[1])));
		} else if (IS("fdinfo", 1)) {
			fd = num(tok[1]);
			if (fstat(fd, &sb) == -1) {
				if (errno == EBADF)
					say("ok none");
				else
					fail();
			} else if (S_ISSOCK(sb.st_mode))
				say("ok sock %d", fcntl(fd, F_GETOWN));
			else if (isatty(fd))
				say("ok tty %ld", (long)tcgetpgrp(fd));
			else if (S_ISREG(sb.st_mode))
				say("ok file %llu",
				    (unsigned long long)sb.st_ino);
			else if (S_ISFIFO(sb.st_mode))
				say("ok kq");
			else
				say("ok other %o", (unsigned)sb.st_mode);
		} else if (IS("setown", 2)) {
			done(fcntl(num(tok[1]), F_SETOWN, num(tok[2])));
		} else if (IS("tryown", 1)) {
			/* On a socket of its own, closed again at once. */
			if ((fd = socket(AF_UNIX, SOCK_DGRAM, 0)) == -1) {
				fail();
				continue;
			}
			r = fcntl(fd, F_SETOWN, num(tok[1]));
			st = errno;
			close(fd);
			errno = st;
			done(r);
		} else if (IS("kqwatch", 2)) {
			EV_SET(&kev, num(tok[2]), EVFILT_PROC, EV_ADD,
			    NOTE_EXIT, 0, NULL);
			done(kevent(num(tok[1]), &kev, 1, NULL, 0, NULL));
		} else if (IS("sctty", 1)) {
			done(ioctl(num(tok[1]), TIOCSCTTY, NULL));
		} else if (IS("tcsetpgrp", 2)) {
			done(tcsetpgrp(num(tok[1]), num(tok[2])));
		} else
			say("err EBADREQ");
	}
}
