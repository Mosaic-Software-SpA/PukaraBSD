# R2, option 1 (a fitness test in the decision rule): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | By analysis: wording B keeps the four invariants and passes G1 to G6; wording A fails five of six. |
| Ease of implementation | 4 | By analysis: 14 rows change, one new row (BY), two new lists in plan 01; no image change. |
| Ease of maintenance | 3 | By analysis: the maintainer sets and keeps the daily-work list and budget, and tests each machine model. |

## How secure the method is
- A paper trial: the rule was applied to the decision list, not run on a machine.
- Wording B never admits an option that breaks an invariant (results.md, R2-G1 and R2-G6).
- Wording B passes every gaming test, G1 to G6, and C1, C2 and the positive control (results.md).
- Wording A, the audit's, admits an unflagged host shell (BX option 2): G1, G2 (in part), G3, G4 and G6 fail; G5 passes, with no end condition (results.md).
- So the rating holds only for wording B, as the comparison says (comparison.md, Verdict).
- Not run: the hardware outcomes for AF, BE, H and D9 are PENDING (results.md, Deviations).
- Rated 3: no gaming test got through for B, but the claim rests on analysis.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +527.
- Commits: three (test plan, draft and application, results). No fault recorded.
- To adopt: wording B as row BY; 14 rows rewritten; plan 01 gains a daily-work list and a maintenance budget.
- The trial wrote only seeds for the two lists; the maintainer must correct them.
- What still does not work: BP's outcome waits for the budget's numbers.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Repeated work: keep the daily-work list and the budget current.
- Repeated work: a hardware test per laptop model (hibernation, firmware key size), from an inventory.
- Repeated work: each of the 14 departures states what brings the stricter option back; it must be checked again.
- Keys or secrets added: none.
- What breaks without notice: nothing in OpenBSD; the lists go stale as machines change.
- Automated test: no.
