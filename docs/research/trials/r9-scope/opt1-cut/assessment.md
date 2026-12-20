# R9, option 1 (cut the scope): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | By analysis plus one run: the cuts give up nothing the image can run today; the decisive kernel half was not run |
| Ease of implementation | 4 | By analysis: two plan files (67 and 151 lines) written in one round; the measurement needed two harness retries |
| Ease of maintenance | 4 | By analysis: removes two architectures and U's work; each cut is recorded with the test that ends it; one inventory pending |

## How secure the method is
- The cut gives up arm64 and riscv64 tier-1 protection; none runs there today (results.md, R9-T1).
- It gives up per-boot relinking of the kernel, `ld.so`, `libc`, `libcrypto` and twelve programs. The alpha already has it off.
- The measurement showed relinking cannot be turned on in today's image without the boot breaking (results.md, R9-M2; comparison.md).
- Where that result depends on OpenBSD's own code: see the private upstream note.
- Not run: R9-M4, R9-M5 (re-flag and boot) and R9-K1 to K3 (kernel relink at securelevel 2) (results.md, lines 44-45).
- So the "nothing lost" claim for the kernel half rests on reading the sources, not on a run.
- The sanitizer cut moves work, removes none, and depends on cut 4's host (results.md, R9-T2).

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +945.
- Plan text: `draft.md` 67 lines, `application.md` 151 lines (commit 4e93235).
- Measurement scripts: 370 lines (72594bd) and 74 lines not run (74c22c9); trial-only, under docs.
- Fault: M1 first attempt, garbled boot command under host load (the test's).
- Fault: M3 first attempt, unclean file systems after M2's hard stop (the test's).
- Still open: cut 4 is PENDING an inventory of the business's machines.
- One image build about 6.5 minutes, boot test 5 to 7 minutes (opt2-keep results.md, measured costs).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Repeated work: check at each release whether a cut's ending test is now met (a TPM driver, the inventory).
- Keys or secrets added: none.
- Breaks without notice: nothing that ships; the relinking state is the alpha's.
- Automated test: no; the measurement scripts can be rerun by hand.
