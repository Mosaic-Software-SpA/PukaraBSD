# R12, TLA+ model of the cell rules: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | By analysis: TLC ran every check; mutations caught; holds for the model, not run on the image |
| Ease of implementation | 3 | 435-line model plus 64 and 33 lines; fairness corrected twice; broad run stopped for size |
| Ease of maintenance | 3 | By analysis: the model must be updated by hand when the cell code changes |

## How secure the method is
- A process option: it checks the cell rules, it adds no protection to the image.
- TLC itself ran (no substitute checker), every check rerun on the final model (results.md, line 10).
- Properties P1 to P4, P5 (most), P6 hold; the expected violations (P5 tracer, P7, P8, X1 to X4) were found and mapped to the code.
- Positive controls: mutations M1, M2, M3 each made the model fail (results.md, M1 to M3 rows).
- The downloaded jar ran only in a container with no network, read-only, all capabilities dropped (results.md line 8).
- Not run: the broad check to depth 12 (stopped in level 9 after 3.7 million states); nothing on the image (results.md lines 113, 114).
- Limit: finer interleavings and memory ordering are outside the model (results.md line 108).

## How easy it was to implement
- Size: docs +5646 (mostly TLC output); model `CellModel.tla` 435 lines, `MC.tla` 64, `run-tlc.sh` 33.
- Fault: the P7L liveness check reported a false violation twice; the model's fairness was corrected twice. The option's (results.md line 86).
- Fault: X3 found more than the plan expected. The plan's.
- Still not done: the broad run to full depth.
- One cycle: the broad run reached level 9 in 3 minutes; the small checks are quicker.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Work repeated: update the model by hand when the cell code in the kernel changes, and rerun TLC.
- Keys or secrets added: none.
- Tooling: Java and a pinned `tla2tools.jar`, run in a container.
- Breaks without notice: the model can drift from the kernel code; no test compares them.
- Automated test: no; TLC is run by hand with `run-tlc.sh`.
