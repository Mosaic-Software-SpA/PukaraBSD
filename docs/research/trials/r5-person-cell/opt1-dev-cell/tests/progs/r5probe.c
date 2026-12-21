/*
 * r5probe: one test program for the R5 trials (development cell; approval
 * on the host). Each subcommand tries one thing and prints one line:
 *   "WHAT: ok [detail]"            exit 0
 *   "WHAT: ERRNAME (message)"      exit 1
 * so that a test reads the outcome (the errno), not only an exit status.
 * It is deliberately not on the verification list: it is "her own code".
 *
 * Trial tooling, not part of the release. SPDX-License-Identifier: ISC
 */

#include <sys/types.h>
#include <sys/event.h>
#include <sys/ktrace.h>
#include <sys/mman.h>
#include <sys/ptrace.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>

#include <netinet/in.h>
#include <arpa/inet.h>

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define KERN_PUKARA			92
#define KERN_PUKARA_CELL		1
#define KERN_PUKARA_CELLOF		2
#define KERN_PUKARA_CELLKILL		3
#define KERN_PUKARA_CELLMAXPROC		4
#define KERN_PUKARA_VEXEC_ADD		5
#define KERN_PUKARA_VEXEC_MODE		6
#define KERN_PUKARA_VEXEC_COUNT		7

#ifndef VERSION
#define VERSION "probe"
#endif

static const char *what = "?";

static const char *
errname(int e)
{
	switch (e) {
	case EPERM: return "EPERM";
	case ENOENT: return "ENOENT";
	case ESRCH: return "ESRCH";
	case EINTR: return "EINTR";
	case EIO: return "EIO";
	case EBADF: return "EBADF";
	case ECHILD: return "ECHILD";
	case EAGAIN: return "EAGAIN";
	case ENOMEM: return "ENOMEM";
	case EACCES: return "EACCES";
	case EFAULT: return "EFAULT";
	case EBUSY: return "EBUSY";
	case EEXIST: return "EEXIST";
	case EXDEV: return "EXDEV";
	case ENOTDIR: return "ENOTDIR";
	case EISDIR: return "EISDIR";
	case EINVAL: return "EINVAL";
	case ENOSPC: return "ENOSPC";
	case EROFS: return "EROFS";
	case ENOSYS: return "ENOSYS";
	case EOPNOTSUPP: return "EOPNOTSUPP";
	case ENETUNREACH: return "ENETUNREACH";
	case ECONNREFUSED: return "ECONNREFUSED";
	case ETIMEDOUT: return "ETIMEDOUT";
	case EHOSTUNREACH: return "EHOSTUNREACH";
	case EADDRNOTAVAIL: return "EADDRNOTAVAIL";
	case EDQUOT: return "EDQUOT";
	case ENOTSUP: return "ENOTSUP";
	case EFBIG: return "EFBIG";
	case ENOTTY: return "ENOTTY";
	default: return "E?";
	}
}

static int
fail(int e)
{
	printf("%s: %s (%s)\n", what, errname(e), strerror(e));
	return (1);
}

static int
ok(const char *detail)
{
	printf("%s: ok%s%s\n", what, detail ? " " : "", detail ? detail : "");
	return (0);
}

static long
num(const char *s)
{
	char *end;
	long v;

	errno = 0;
	v = strtol(s, &end, 10);
	if (errno || *s == '\0' || *end != '\0') {
		fprintf(stderr, "r5probe: not a number: %s\n", s);
		exit(2);
	}
	return (v);
}

static int
pk_get(int id, int *value)
{
	int mib[3] = { CTL_KERN, KERN_PUKARA, id };
	size_t len = sizeof(*value);

	return (sysctl(mib, 3, value, &len, NULL, 0));
}

static int
pk_set(int id, const void *value, size_t len)
{
	int mib[3] = { CTL_KERN, KERN_PUKARA, id };

	return (sysctl(mib, 3, NULL, NULL, (void *)value, len));
}

static int
tcp_connect(const char *host, int port, int rtable, int timeout_ms)
{
	struct sockaddr_in sin;
	struct pollfd pfd;
	socklen_t elen;
	int s, e;

	memset(&sin, 0, sizeof(sin));
	sin.sin_family = AF_INET;
	sin.sin_port = htons(port);
	if (inet_pton(AF_INET, host, &sin.sin_addr) != 1) {
		fprintf(stderr, "r5probe: not an IPv4 address: %s\n", host);
		exit(2);
	}
	if ((s = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0)) == -1)
		return (-errno);
	if (rtable >= 0 &&
	    setsockopt(s, SOL_SOCKET, SO_RTABLE, &rtable, sizeof(rtable)) == -1) {
		e = errno;
		close(s);
		return (-e);
	}
	if (connect(s, (struct sockaddr *)&sin, sizeof(sin)) == -1) {
		if (errno != EINPROGRESS) {
			e = errno;
			close(s);
			return (-e);
		}
		pfd.fd = s;
		pfd.events = POLLOUT;
		if (poll(&pfd, 1, timeout_ms) <= 0) {
			close(s);
			return (-ETIMEDOUT);
		}
		elen = sizeof(e);
		if (getsockopt(s, SOL_SOCKET, SO_ERROR, &e, &elen) == -1)
			e = errno;
		if (e != 0) {
			close(s);
			return (-e);
		}
	}
	fcntl(s, F_SETFL, 0);
	return (s);
}

/* Read one line (or what arrives in timeout_ms) into buf. */
static ssize_t
read_some(int s, char *buf, size_t size, int timeout_ms)
{
	struct pollfd pfd;
	ssize_t n;

	pfd.fd = s;
	pfd.events = POLLIN;
	if (poll(&pfd, 1, timeout_ms) <= 0)
		return (-1);
	if ((n = read(s, buf, size - 1)) < 0)
		return (-1);
	buf[n] = '\0';
	buf[strcspn(buf, "\r\n")] = '\0';
	return (n);
}

static int
usage(void)
{
	fprintf(stderr,
	    "usage: r5probe id | version\n"
	    "  kill|term|attach|setown|kq|getpgid|getsid|getprio|procargs|listed|cellof PID\n"
	    "  ktrace PID TRACEFILE\n"
	    "  setcell N | vexecadd | vexecmode N | cellkill N | maxproc N | hostname NAME\n"
	    "  setrtable N | sortable N\n"
	    "  read PATH | write PATH | connect-unix PATH | mmapx PATH | exec PATH [ARG...]\n"
	    "  connect ADDR PORT [RTABLE] | banner ADDR PORT | udp ADDR PORT TEXT\n"
	    "  serve PORT | client ADDR PORT COUNT\n"
	    "  forks N | spin SECONDS\n");
	return (2);
}

int
main(int argc, char **argv)
{
	char buf[512];
	int v, s;

	if (argc < 2)
		return (usage());
	what = argv[1];

	if (strcmp(what, "version") == 0) {
		printf("r5probe %s\n", VERSION);
		return (0);
	}
	if (strcmp(what, "id") == 0) {
		int cell = -1;

		if (pk_get(KERN_PUKARA_CELL, &cell) == -1)
			cell = -errno;
		snprintf(buf, sizeof(buf), "uid=%d euid=%d gid=%d cell=%d rtable=%d pid=%d",
		    (int)getuid(), (int)geteuid(), (int)getgid(), cell,
		    getrtable(), (int)getpid());
		return (ok(buf));
	}

	/* ---- process paths ---------------------------------------------- */
	if (argc == 3 && strcmp(what, "kill") == 0)
		return (kill(num(argv[2]), 0) == -1 ? fail(errno) : ok(NULL));
	if (argc == 3 && strcmp(what, "term") == 0)
		return (kill(num(argv[2]), SIGTERM) == -1 ? fail(errno) : ok(NULL));
	if (argc == 3 && strcmp(what, "attach") == 0) {
		pid_t pid = num(argv[2]);
		int status;

		if (ptrace(PT_ATTACH, pid, NULL, 0) == -1)
			return (fail(errno));
		waitpid(pid, &status, 0);
		ptrace(PT_DETACH, pid, (caddr_t)1, 0);
		return (ok("attached and detached"));
	}
	if (argc == 4 && strcmp(what, "ktrace") == 0) {
		pid_t pid = num(argv[2]);

		if (ktrace(argv[3], KTROP_SET, KTRFAC_SYSCALL, pid) == -1)
			return (fail(errno));
		ktrace(argv[3], KTROP_CLEAR, KTRFAC_SYSCALL, pid);
		return (ok("traced and cleared"));
	}
	if (argc == 3 && strcmp(what, "setown") == 0) {
		int sv[2];

		if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == -1)
			return (fail(errno));
		if (fcntl(sv[0], F_SETOWN, (int)num(argv[2])) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "kq") == 0) {
		struct kevent kev;
		int kq;

		if ((kq = kqueue()) == -1)
			return (fail(errno));
		EV_SET(&kev, num(argv[2]), EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
		if (kevent(kq, &kev, 1, NULL, 0, NULL) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "getpgid") == 0)
		return (getpgid(num(argv[2])) == -1 ? fail(errno) : ok(NULL));
	if (argc == 3 && strcmp(what, "getsid") == 0)
		return (getsid(num(argv[2])) == -1 ? fail(errno) : ok(NULL));
	if (argc == 3 && strcmp(what, "getprio") == 0) {
		errno = 0;
		if (getpriority(PRIO_PROCESS, num(argv[2])) == -1 && errno != 0)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "procargs") == 0) {
		int mib[4] = { CTL_KERN, KERN_PROC_ARGS, (int)num(argv[2]), KERN_PROC_ARGV };
		static char argbuf[65536];
		size_t len = sizeof(argbuf);

		if (sysctl(mib, 4, argbuf, &len, NULL, 0) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "listed") == 0) {
		int mib[6] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)num(argv[2]),
		    sizeof(struct kinfo_proc), 1 };
		struct kinfo_proc kp;
		size_t len = sizeof(kp);

		if (sysctl(mib, 6, &kp, &len, NULL, 0) == -1)
			return (fail(errno));
		if (len == 0)
			return (fail(ESRCH));
		snprintf(buf, sizeof(buf), "uid=%u ppid=%d comm=%s", kp.p_uid,
		    kp.p_ppid, kp.p_comm);
		return (ok(buf));
	}
	if (argc == 3 && strcmp(what, "cellof") == 0) {
		int mib[4] = { CTL_KERN, KERN_PUKARA, KERN_PUKARA_CELLOF, (int)num(argv[2]) };
		size_t len = sizeof(v);

		if (sysctl(mib, 4, &v, &len, NULL, 0) == -1)
			return (fail(errno));
		snprintf(buf, sizeof(buf), "cell=%d", v);
		return (ok(buf));
	}

	/* ---- privileged writes ------------------------------------------- */
	if (argc == 3 && strcmp(what, "setcell") == 0) {
		v = num(argv[2]);
		return (pk_set(KERN_PUKARA_CELL, &v, sizeof(v)) == -1 ? fail(errno) : ok(NULL));
	}
	if (argc == 2 && strcmp(what, "vexecadd") == 0) {
		unsigned char h[32];
		int before = -1, after = -1;

		memset(h, 0x5a, sizeof(h));	/* any non-zero hash */
		pk_get(KERN_PUKARA_VEXEC_COUNT, &before);
		if (pk_set(KERN_PUKARA_VEXEC_ADD, h, sizeof(h)) == -1) {
			int e = errno;

			pk_get(KERN_PUKARA_VEXEC_COUNT, &after);
			printf("vexecadd: count before=%d after=%d\n", before, after);
			return (fail(e));
		}
		pk_get(KERN_PUKARA_VEXEC_COUNT, &after);
		snprintf(buf, sizeof(buf), "count before=%d after=%d", before, after);
		return (ok(buf));
	}
	if (argc == 3 && strcmp(what, "vexecmode") == 0) {
		v = num(argv[2]);
		return (pk_set(KERN_PUKARA_VEXEC_MODE, &v, sizeof(v)) == -1 ? fail(errno) : ok(NULL));
	}
	if (argc == 3 && strcmp(what, "cellkill") == 0) {
		v = num(argv[2]);
		return (pk_set(KERN_PUKARA_CELLKILL, &v, sizeof(v)) == -1 ? fail(errno) : ok(NULL));
	}
	if (argc == 3 && strcmp(what, "maxproc") == 0) {
		v = num(argv[2]);
		return (pk_set(KERN_PUKARA_CELLMAXPROC, &v, sizeof(v)) == -1 ? fail(errno) : ok(NULL));
	}
	if (argc == 3 && strcmp(what, "hostname") == 0) {
		int mib[2] = { CTL_KERN, KERN_HOSTNAME };

		if (sysctl(mib, 2, NULL, NULL, argv[2], strlen(argv[2])) == -1)
			return (fail(errno));
		return (ok(NULL));
	}

	/* ---- routing tables --------------------------------------------- */
	if (argc == 3 && strcmp(what, "setrtable") == 0) {
		if (setrtable(num(argv[2])) == -1)
			return (fail(errno));
		snprintf(buf, sizeof(buf), "rtable now %d", getrtable());
		return (ok(buf));
	}
	if (argc == 3 && strcmp(what, "sortable") == 0) {
		v = num(argv[2]);
		if ((s = socket(AF_INET, SOCK_DGRAM, 0)) == -1)
			return (fail(errno));
		if (setsockopt(s, SOL_SOCKET, SO_RTABLE, &v, sizeof(v)) == -1)
			return (fail(errno));
		return (ok(NULL));
	}

	/* ---- files ------------------------------------------------------- */
	if (argc == 3 && strcmp(what, "read") == 0) {
		int fd;

		if ((fd = open(argv[2], O_RDONLY)) == -1)
			return (fail(errno));
		if (read(fd, buf, 1) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "write") == 0) {
		int fd;

		if ((fd = open(argv[2], O_WRONLY | O_APPEND | O_CREAT, 0644)) == -1)
			return (fail(errno));
		if (write(fd, "r5probe was here\n", 17) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "connect-unix") == 0) {
		struct sockaddr_un sun;

		memset(&sun, 0, sizeof(sun));
		sun.sun_family = AF_UNIX;
		if (strlcpy(sun.sun_path, argv[2], sizeof(sun.sun_path)) >= sizeof(sun.sun_path))
			return (fail(ENAMETOOLONG));
		if ((s = socket(AF_UNIX, SOCK_STREAM, 0)) == -1)
			return (fail(errno));
		if (connect(s, (struct sockaddr *)&sun, sizeof(sun)) == -1)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc == 3 && strcmp(what, "mmapx") == 0) {
		int fd;

		if ((fd = open(argv[2], O_RDONLY)) == -1)
			return (fail(errno));
		if (mmap(NULL, 4096, PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0) == MAP_FAILED)
			return (fail(errno));
		return (ok(NULL));
	}
	if (argc >= 3 && strcmp(what, "exec") == 0) {
		execv(argv[2], argv + 2);
		return (fail(errno));
	}

	/* ---- network ----------------------------------------------------- */
	if ((argc == 4 || argc == 5) && strcmp(what, "connect") == 0) {
		s = tcp_connect(argv[2], num(argv[3]), argc == 5 ? (int)num(argv[4]) : -1, 5000);
		return (s < 0 ? fail(-s) : ok(NULL));
	}
	if (argc == 4 && strcmp(what, "banner") == 0) {
		s = tcp_connect(argv[2], num(argv[3]), -1, 5000);
		if (s < 0)
			return (fail(-s));
		if (read_some(s, buf, sizeof(buf), 5000) <= 0)
			return (fail(ETIMEDOUT));
		{
			char detail[600];

			snprintf(detail, sizeof(detail), "banner=[%s]", buf);
			return (ok(detail));
		}
	}
	if (argc == 5 && strcmp(what, "udp") == 0) {
		struct sockaddr_in sin;

		memset(&sin, 0, sizeof(sin));
		sin.sin_family = AF_INET;
		sin.sin_port = htons(num(argv[3]));
		if (inet_pton(AF_INET, argv[2], &sin.sin_addr) != 1)
			return (usage());
		if ((s = socket(AF_INET, SOCK_DGRAM, 0)) == -1)
			return (fail(errno));
		if (sendto(s, argv[4], strlen(argv[4]), 0, (struct sockaddr *)&sin,
		    sizeof(sin)) == -1)
			return (fail(errno));
		return (ok("sent"));
	}
	if (argc == 3 && strcmp(what, "serve") == 0) {
		/* A small long-running service: one reply line per connection. */
		struct sockaddr_in sin;
		unsigned long served = 0;
		int one = 1, c;

		memset(&sin, 0, sizeof(sin));
		sin.sin_family = AF_INET;
		sin.sin_port = htons(num(argv[2]));
		sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		if ((s = socket(AF_INET, SOCK_STREAM, 0)) == -1)
			return (fail(errno));
		setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
		if (bind(s, (struct sockaddr *)&sin, sizeof(sin)) == -1 ||
		    listen(s, 64) == -1)
			return (fail(errno));
		ok("listening");
		fflush(stdout);
		signal(SIGPIPE, SIG_IGN);
		for (;;) {
			if ((c = accept(s, NULL, NULL)) == -1)
				continue;
			served++;
			(void)read_some(c, buf, sizeof(buf), 2000);
			snprintf(buf, sizeof(buf), "pong %lu pid %d\n", served, (int)getpid());
			(void)write(c, buf, strlen(buf));
			close(c);
		}
	}
	if (argc == 5 && strcmp(what, "client") == 0) {
		struct timespec t0, t1;
		long n = num(argv[4]), i, good = 0, bad = 0;
		double secs;

		clock_gettime(CLOCK_MONOTONIC, &t0);
		for (i = 0; i < n; i++) {
			s = tcp_connect(argv[2], num(argv[3]), -1, 5000);
			if (s < 0) {
				bad++;
				continue;
			}
			(void)write(s, "ping\n", 5);
			if (read_some(s, buf, sizeof(buf), 5000) > 0 &&
			    strncmp(buf, "pong ", 5) == 0)
				good++;
			else
				bad++;
			close(s);
		}
		clock_gettime(CLOCK_MONOTONIC, &t1);
		secs = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) / 1e9;
		snprintf(buf, sizeof(buf), "good=%ld bad=%ld seconds=%.2f last=[%s]",
		    good, bad, secs, good ? "pong" : "-");
		return (bad == 0 ? ok(buf) : (printf("client: %s\n", buf), 1));
	}

	/* ---- resources --------------------------------------------------- */
	if (argc == 3 && strcmp(what, "forks") == 0) {
		long n = num(argv[2]), i, started = 0;
		int first_errno = 0;
		pid_t *kids = calloc(n, sizeof(pid_t));

		if (kids == NULL)
			return (fail(errno));
		for (i = 0; i < n; i++) {
			pid_t p = fork();

			if (p == 0) {
				pause();
				_exit(0);
			}
			if (p == -1) {
				if (first_errno == 0)
					first_errno = errno;
				continue;
			}
			kids[started++] = p;
		}
		for (i = 0; i < started; i++)
			kill(kids[i], SIGKILL);
		while (wait(NULL) > 0)
			;
		snprintf(buf, sizeof(buf), "asked=%ld started=%ld first_error=%s", n,
		    started, first_errno ? errname(first_errno) : "none");
		return (ok(buf));
	}
	if (argc == 3 && strcmp(what, "spin") == 0) {
		time_t end = time(NULL) + num(argv[2]);
		volatile unsigned long n = 0;

		while (time(NULL) < end)
			n++;
		snprintf(buf, sizeof(buf), "iterations=%lu", (unsigned long)n);
		return (ok(buf));
	}
	return (usage());
}
