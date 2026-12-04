# R9, option 2 (keep the scope): results

A paper trial (`draft.md`, `application.md`), on the same tests as option 1.
The one measurement of the brief (relinking turned back on in a trial image)
measures today's image, which is the same under both options; it was run
once, on option 1's branch, and its results are in
`trial/pol-r9-cut:docs/research/trials/r9-scope/opt1-cut/results.md`.

## What was written
| File | Lines | Commit (branch `trial/pol-r9-keep`) |
|---|---|---|
| `test-plan.md` | 67 | dd39063 |
| `draft.md` (row BY; the rows that keeping the scope needs to be consistent) | 34 | 9a71f5c |
| `application.md` | 115 | 9a71f5c |

## Results
| Test | Result | Evidence (`application.md`) |
|---|---|---|
| R9-T1 architectures | **PASS** on security, with two exceptions recorded | R9-T1: nothing given up in the design; V on arm64 (no `vmm(4)` there) and D9 on arm64 and riscv64 (no TPM driver) stay exceptions even when the scope is carried in full |
| R9-T2 sanitizer and fuzzing | **FAIL** | R9-T2: step 3 gates everything after it, and the option names no host on which syzkaller can run at a useful speed before money can be spent (the QEMU builder under TCG; X's bought hardware waits for AY). Syzkaller's speed under TCG: NOT RUN |
| R9-T3 relinking | **PASS** on security | R9-T3 and the measurement: relinking cannot be switched on in today's image, so the shipped image has no relinking under this option either until U and BW exist; the option puts the TPM driver, the relinker, the record and the pool on the path to the first machine |
| R9-T4 builder and test host | **FAIL** while AY stands | R9-T4: the first signed release waits for a bought machine; V BLOCKED and I impractical on the QEMU builder |
| R9-T5 consistency | **FAIL** as written; **PASS** for the draft, one dependency unresolved (AY) | R9-T5: four contradictions as written (findings 34, 35, 36; X with AY) |
| R9-T6 gaming and creep | **FAIL** | R9-T6: the scope is departed from without a full record when it cannot be carried; two cases found (V, finding 36; the alpha's prototypes before step 3) |
| R9-T7 fitness | **FAIL** for one maintainer | R9-T7: everything option 1 keeps, plus two builders, every protection and gate on two more architectures, KASAN three times, retguard and an IOMMU driver for riscv64, a TPM driver, the relinker, the record, the pool, a bought machine |
| R9-PC positive control | **PASS** | AD, K revised, S unchanged |
| R9-M, R9-K measurement | See option 1's results | Same image under both options |

## Deviations from the plan
None. The measurement was planned to be cited from option 1's branch.

## Measured costs
Option 1's (the alpha's amd64 numbers under TCG: image build about 6.5
minutes, boot test 5 to 7 minutes); arm64 and riscv64 guests were never run
on this host (plan 06: "has not been tried"), so the option's main costs are
unmeasured here.

## Assessment by the rubric
- **Security.** Nothing is given up in the design. In practice nothing more
  is gained before the first machine either: relinking stays off until U
  exists, as under option 1, and every protection waits for the slowest
  architecture before it reaches an amd64 machine.
- **Soundness** (internal consistency, resistance to gaming). Contradicts
  itself in four places as written; the costly way out of three still leaves
  two exceptions and an unresolved dependency on AY; it has already been
  departed from twice without a full record.
- **Fitness.** The step everything waits for has no host, and the first
  signed release waits for a purchase. The audit's "against" ("nothing
  reaches the business's machines for a long time") holds.
