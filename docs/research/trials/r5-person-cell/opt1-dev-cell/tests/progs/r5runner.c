/*
 * r5runner FILE: a "loader". Reads FILE (raw position-independent machine
 * code without relocations) into anonymous memory, makes it executable the
 * W^X way (written first, then read+execute), and calls it as
 * int entry(int (*printf)(const char *, ...)). For the R5 trial's H4: one
 * approval of a program like this admits any code. ISC.
 */
#include <sys/types.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <err.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

typedef int (*entry_t)(int (*)(const char *, ...));

int
main(int argc, char **argv)
{
	struct stat st;
	entry_t f;
	void *p;
	int fd, r;

	if (argc != 2)
		errx(2, "usage: r5runner FILE");
	if ((fd = open(argv[1], O_RDONLY)) == -1 || fstat(fd, &st) == -1)
		err(1, "%s", argv[1]);
	if (st.st_size <= 0 || st.st_size > (1 << 20))
		errx(1, "%s: bad size", argv[1]);
	p = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (p == MAP_FAILED)
		err(1, "mmap");
	if (read(fd, p, st.st_size) != st.st_size)
		err(1, "read");
	if (mprotect(p, st.st_size, PROT_READ | PROT_EXEC) == -1)
		err(1, "mprotect");
	f = (entry_t)p;
	r = f(printf);
	fflush(stdout);
	printf("r5runner: payload returned 0x%x\n", r);
	return (0);
}
