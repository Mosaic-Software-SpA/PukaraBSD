# R1, option 2 (leave the gate, read the details log): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | The unchanged gate exited 0 on 7 of 9 injected regressions; the method accepts that by design |
| Ease of implementation | 5 | Nothing to write: no code changed |
| Ease of maintenance | 2 | A careful manual read of the details log after every run, which still misses some faults |

## How secure the method is
- The gate caught 2 of 9 mutations: M2a and M4 (results.md, line 70).
- It exited 0 on M1, M2b, M3, M4c, M5, M6 and M7, each a regression of a property it claims to check.
- M7 (cell checks outside every cell) was silent: no line shows it (results.md line 64).
- M4c shows only by comparing a number with a healthy run.
- Rated 1 because the method relies on a reader, not the gate, and the runs show that faults pass with exit 0 by design.

## How easy it was to implement
- Size: openbsd-patch 0, image 0, tools 0, build 0; docs +442 (plan and results only).
- Rated 5 because nothing ships and nothing was changed.
- Faults on the way: the M6 setup reported exit 2 because `mutate.sh` was edited during it. The test's.
- What still does not work: the gate itself, as above.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Work repeated: a careful read of the details log (about 340 lines) after every run, with knowledge of a healthy run.
- Keys or secrets added: none.
- Breaks without notice: any new silent check; nothing would catch it except the reader.
- Automated test: no; the existing gate does not catch most of these regressions.
