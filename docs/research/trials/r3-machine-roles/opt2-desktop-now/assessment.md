# R3, option 2 (the desktop in tier 1 now): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | By analysis: by design, browser JIT code runs on the host unchecked and DRM enters tier 1 without the fuzz gate. |
| Ease of implementation | 2 | By analysis: 8 plans amended, 14 rows or more; rests on an untested VT switch and a host class the kernel lacks. |
| Ease of maintenance | 2 | By analysis: two package sets, the second following browser and office releases; DRM in the kernel. |

## How secure the method is
- A paper trial: no guest was run (results.md, opening).
- A browser's JIT makes anonymous memory executable; patch 0101 checks files only (results.md, R3-T4).
- So the host would run code no list names. The first draft missed it; it was then recorded.
- DRM (about 6.8 M of the kernel's 10.0 M lines) enters tier 1 without plan 22's fuzz gate (R3-T1).
- Under X11 any client reads the others' input and screen; people's egress opens (results.md, Assessment).
- None of these is bounded by a test.
- Not run: the desktop evidence E1 to E9 (R3-E).
- Rated 1: the method takes protections away by design; the comparison says tests cannot remove them.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +276.
- Commits: three. One fault: the first draft did not record the JIT departure; corrected in 4dbc39a (the option's).
- To adopt: 8 rows rewritten or added, at least 6 more, plans 11, 15, 16, 19, 21, 22, 26 and the threat model.
- Untested mechanism 1: a VT switch to a broker-owned screen while the compositor runs (Q).
- Untested mechanism 2: a host class of packages, which the kernel does not have.
- The host class (W7) and the update path (W10) are coupled designs (R3-T2).
- First machine for anyone at W14, after 13 items.

## How easy it is to maintain
- Patch to OpenBSD's own files: a host class would need a kernel change (not written).
- Own code that ships: none yet.
- Repeated work: a second package set, following browser and office security releases.
- Repeated work: DRM and its firmware, per graphics model.
- Keys or secrets added: none named.
- What breaks without notice: DRM and browser releases; no test covers them yet.
- Automated test: no.
