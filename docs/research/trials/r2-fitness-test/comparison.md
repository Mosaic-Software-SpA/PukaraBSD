# R2, the decision rule: comparison

Both options were tried on paper, on the same tests (R2-T1 to T7, R2-G1 to
G6, R2-C1, R2-C2, R2-PC), against the decision list at `d48e75f`.

| Option | Branch | Draft and application | Results |
|---|---|---|---|
| 1. A fitness test in the rule | `trial/pol-r2-fitness` | d934483 | 9d75741 (`docs/research/trials/r2-fitness-test/opt1-fitness/results.md`) |
| 2. Keep the rule, record exceptions under BN | `trial/pol-r2-exceptions` | b3db457 | 7ec28b4 (`.../opt2-exceptions/results.md`) |

## Verdict
**Option 1, in the tight wording (B) written by the trial, not in the
audit's wording (A).** Wording B keeps the four invariants and resists every
gaming test; option 2 and wording A do not.

> Rule: an option is viable only if it keeps the four invariants and is fit
> for the use. [Invariants; Fit, against plan 01's daily-work list and
> maintenance budget; Evidence, a recorded test or counted cost; Choice, the
> most secure viable option, with what it gives up and what brings the
> stricter option back; Roles; No viable option: open, or a BN exception with
> an end date.] (Full text: option 1's `draft.md`, wording B.)

## By the rubric
| | Option 1, wording B | Option 1, wording A | Option 2 |
|---|---|---|---|
| Security (what protection is given up) | Each departure stated precisely, bounded, with its return condition (14 rows: AF, BE, BP, BS, D8, AJ, AK, AH, H, AN, X, BM, AC with D3, BF). Never an option that breaks an invariant | Admits BX's option 2, an unflagged host shell (G1, G6) | The same losses as option 1 as entries E1 to E16, but any rule can be excepted, an invariant included (G1, G6) |
| Soundness: consistency | Passes C1 and C2 | Silent when no option is fit (AJ, AK under AY; BS for a desktop) | Fails C1: BN covers the founding rules only and must be widened first; rows AF, BP, BS then describe what does not ship. Fails R2-X: BN's machine-level approvals need keys that AJ and AY rule out |
| Soundness: gaming | Passes G1 to G6 | Fails five of six (G2 in part) | Fails G1 to G6; 16 entries on the first application, nothing retires one |
| Fitness | The use becomes the test; the budget needs numbers and the inventory comes first | As B | The decision list stops describing what ships |

## Where option 2 is better, and why it does not decide
Under option 2 the stricter choice stays the shipped default and only a
machine whose operator departs gives a protection up. That holds only while
the machine-level approval works, and today it cannot (R2-X): the approval
would have to be switched off at setup (BN, BU), leaving only the record.

## What the evidence here cannot decide
- Hardware outcomes: AF's hibernation, BE's key size, H's removable disk and
  D9 wait for an inventory of the business's machines (third audit,
  item 17) and a test on each model.
- Maintenance outcomes: BP turns on the budget's numbers, which the
  maintainer sets in plan 01; the trial wrote only seeds.

## For the other decisions
Wording B's "Roles" clause is what makes R3's option 1 admissible: a role
that does not serve part of the use must say which part and where it is
served meanwhile. Its "No viable option" clause is R10's case (AJ, AK
under AY).
