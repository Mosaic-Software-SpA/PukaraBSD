# R11, privileged-groups: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | All 87 groups below 1000 refused at cell entry in a run, with controls; some cases not run |
| Ease of implementation | 3 | One small kernel change; worked on the first trial run; one harness fault |
| Ease of maintenance | 3 | Changes only PukaraBSD's own kernel files inside patch 0101; a test script covers it |

## How secure the method is
- On the alpha, a process entered a cell with any of the 87 groups below 1000 and used them (results.md, PG-3, PG-9).
- The trial kernel refused every one, as effective and as supplementary group (results.md, PG-3, PG-4, PG-5).
- Attack PG-9 (raw disk, `/dev/ksyms`, `spwd.db`, `utmp`) held; each control without the group fails (PG-9c).
- Refusals come from the kernel, not the launcher (PG-8); each is logged, rate limited (PG-7, PG-11).
- Trial log: `session-pg-trial-20261203T053848Z.out`, 119 ok, 0 FAIL.
- Not run: group 4's own power, a real or saved group unlike the effective one, a rebuilt release (results.md, "Not shown, not run").
- Remaining by design: a group from 1000 up given power by the operator is not covered.

## How easy it was to implement
- Size: openbsd-patch +101 -20 (patch lines in 0101), image +0, tools +153 -4, build +0, docs +120.
- Commits: plan, implementation, results; no fix rounds on the code.
- Fault: `signify` refuses the trial's symlinked `.sig` files and the fetch script then deleted the link. Test harness, not the option; fixed by copying the files.
- What still does not work: nothing found.
- One kernel build took 193 s.

## How easy it is to maintain
- Patch to OpenBSD's own files: none new. The change is inside patch 0101, in `sys/kern/kern_pukara.c` and `sys/sys/pukara.h`, which are PukaraBSD's own files that the patch adds.
- It relies on the existing hook in `execve` (`cell_exec_allowed()`), which patch 0101 already carries.
- Own code that ships: about 60 lines of kernel code and one constant.
- Work per release: none beyond fitting patch 0101, which is needed anyway.
- Keys or secrets: none.
- Can break without notice: if OpenBSD or a package starts giving power to a group of 1000 or more. No test would see that.
- Automated test: yes, `prototype/kernel-tools/cells-test.sh`.
- Specification to update: rule 4 of `docs/specs/cell-interface.md`.
