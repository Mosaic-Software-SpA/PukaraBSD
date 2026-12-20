# R11, vexec-lock: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Verdicts and hashes unchanged in runs on 1 and 2 CPUs; one run each, no real hardware |
| Ease of implementation | 4 | About 40 patch lines in one function; worked on the first run |
| Ease of maintenance | 3 | Inside PukaraBSD's own kernel file, but depends on the kernel lock rules |

## How secure the method is
- This is a performance item; the security question is whether verification is weakened.
- Refusals and logged hashes are the same as on the alpha (results.md, VL-4, VL-5, VL-6).
- The vnode stays locked over the whole file; the lock is released only around the hash itself.
- The stall others saw during a 512 MiB hash fell from 17.1 s to 25.4 ms (2 CPUs) and 9.6 s to 200 ms (1 CPU), VL-3.
- Logs: `session-vl-trial-smp2-20261203T104159Z.out`, `session-vl-trial-smp1-20261203T104543Z.out`.
- Not run: real hardware, a listed file at the 1 GiB limit, more than one run per setup.

## How easy it was to implement
- Size: openbsd-patch +38 -3 (patch lines in 0101), image +0, tools +149 -0, build +0, docs +92.
- Commits: one for plan, test and code, one for results.
- Faults: none recorded in the notes for this item.
- What still does not work: nothing found.

## How easy it is to maintain
- Patch to OpenBSD's own files: none new. The change is in `vexec_hash_chunk()` in `sys/kern/kern_pukara.c`, PukaraBSD's own file inside patch 0101.
- It calls kernel lock internals: `__mp_release_all()`, `__mp_acquire_count()`, `sched_pause()`.
- OpenBSD is slowly taking the kernel lock out of system calls; these calls and rules can change between releases.
- A change of meaning would not show as a build error; VL-3 and VL-6 would catch a stall or a wrong verdict, not every race.
- Own code that ships: about 35 lines.
- Work per release: none beyond fitting patch 0101.
- Keys or secrets: none.
- Automated test: yes, `prototype/kernel-tools/vexec-lock-test.sh`.
