# R1, option 1 (repair the gate): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | The repaired gate failed all 8 injected regressions that ran; M6 not run; kernel rules 1, 6, 7 untestable |
| Ease of implementation | 3 | +361 −103 lines of own test code; a harness fault and a timed-out setup on the way |
| Ease of maintenance | 3 | Medium-sized own test code, no OpenBSD patch; it is itself the automated test |

## How secure the method is
- Here "secure" means: the gate fails a run when a property it claims breaks.
- Clean image passed twice, exit 0, nothing skipped (results.md, C1, C2).
- It failed every mutation that ran: M1 (exit 3), M2a, M2b, M3, M4, M4c, M5, M7 (exit 1) (results.md, line 8 and the runs table).
- Six of these the unchanged gate passes with exit 0 (comparison.md on alpha).
- M6 (fifo check skipped): NOT RUN, log empty after a session restart (results.md line 115).
- Kernel rules 1, 6 and 7 cannot be tested: no process in a cell can be root. The gate prints `untested:` instead of passing them (results.md line 11).
- M4b (a kernel with a broken count): NOT RUN.
- Not 5: one mutation and the root-in-cell attacks were not run.

## How easy it was to implement
- Size: tools +229 −67, build +132 −36, docs +593; no openbsd-patch, no image files.
- Fault: M7 gave exit 1, not the planned 0 (rule 1's check stays the tool's own refusal). Plan's, not the option's.
- Fault: image build failed once on a signify symlink in the trial harness. The test's.
- Fault: M6 setup timed out booting single-user under host load. The test's.
- Fault: M6 run cut off by a session restart. The test's.
- Still not working: M6 unverified; kernel rules 1, 6, 7 untestable.
- One cycle: release 4.8 s, image 517 s; one gate run about 8 min (results.md, Costs).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none in the image's site set beyond the test scripts; 5 files, +361 −103.
- Work repeated per release: none added; each run takes about 14 s longer.
- Keys or secrets added: none.
- Breaks without notice: the log wording `refused exec of PATH` and the counter, if the prototype kernel changes them. The gate would fail, not pass silently.
- Automated test: yes; it is the boot test (`scripts/alpha/boot-test.py`) and its delegated tests.
