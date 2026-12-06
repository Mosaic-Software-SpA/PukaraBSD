# R9, option 2 (keep the scope): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | By analysis: nothing given up in the design, nothing gained sooner; relinking stays off as under option 1 |
| Ease of implementation | 2 | By analysis: 34 lines of draft, but the plan as written contradicts itself and its gating step has no host |
| Ease of maintenance | 1 | By analysis: fails fitness for one maintainer: two more architectures, builders and gates at every release |

## How secure the method is
- Paper trial only; the measurement is option 1's, on the same image (results.md, lines 3-7).
- Nothing is given up in the design (R9-T1, R9-T3).
- V on arm64 and D9 on arm64 and riscv64 stay exceptions even with the full scope (R9-T1).
- Relinking cannot come back before U and BW, so no protection arrives sooner (R9-T3; comparison.md).
- Where that depends on OpenBSD's own code: see the private upstream note.
- Every protection waits for the slowest architecture before it reaches an amd64 machine (results.md, assessment).

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +265.
- Plan text: `draft.md` 34 lines, `application.md` 115 lines (9a71f5c).
- R9-T2 FAIL: step 3 gates everything and no host runs syzkaller usefully.
- R9-T4 FAIL: the first signed release waits for a bought machine (AY).
- R9-T5 FAIL as written: four contradictions; the draft fixes three, AY stays.
- R9-T6 FAIL: the scope was already departed from twice without a full record.
- arm64 and riscv64 guests were never run on this host; the main costs are unmeasured.

## How easy it is to maintain
- Patch to OpenBSD's own files: none by itself; carrying the scope means every protection on three architectures.
- Own code that ships: none in this trial.
- Repeated work: two more builders, every gate on two more architectures, KASAN three times, a TPM driver and the relinker (R9-T7).
- Keys or secrets added: none named.
- Breaks without notice: the purchase dependency (AY) blocks releases.
- Rating 1 because R9-T7 is FAIL for one maintainer.
- Automated test: no.
