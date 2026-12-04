/* payload: machine code the runner loads; no data, no relocations. ISC. */
int
entry(int (*pf)(const char *, ...))
{
	volatile char m[32];
	int i = 0;

	m[i++] = 'u'; m[i++] = 'n'; m[i++] = 'a'; m[i++] = 'p'; m[i++] = 'p';
	m[i++] = 'r'; m[i++] = 'o'; m[i++] = 'v'; m[i++] = 'e'; m[i++] = 'd';
	m[i++] = ' '; m[i++] = 'p'; m[i++] = 'a'; m[i++] = 'y'; m[i++] = 'l';
	m[i++] = 'o'; m[i++] = 'a'; m[i++] = 'd'; m[i++] = ' '; m[i++] = 'r';
	m[i++] = 'a'; m[i++] = 'n'; m[i++] = '\n'; m[i++] = '\0';
	pf((const char *)m);
	return (0x5eed);
}
