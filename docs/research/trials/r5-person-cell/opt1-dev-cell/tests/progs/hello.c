/* hello: "her own program" for the R5 trials; unlisted on purpose. ISC. */
#include <sys/types.h>
#include <sys/sysctl.h>
#include <stdio.h>
#include <unistd.h>
#ifndef VERSION
#define VERSION "v0"
#endif
int
main(void)
{
	int mib[3] = { CTL_KERN, 92, 1 }, cell = -1;	/* kern.pukara.cell */
	size_t len = sizeof(cell);

	if (sysctl(mib, 3, &cell, &len, NULL, 0) == -1)
		cell = -1;
	printf("hello %s uid=%d cell=%d\n", VERSION, (int)getuid(), cell);
	return (0);
}
