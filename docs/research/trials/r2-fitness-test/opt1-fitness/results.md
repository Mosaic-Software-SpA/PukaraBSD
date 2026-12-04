# R2, option 1 (a fitness test in the decision rule): results

A paper trial: the option was written as the text it would put in the
decision list (`draft.md`, two wordings: A, the audit's; B, the tightest
this trial could write) and applied decision by decision
(`application.md`). Every result points to the section that shows it. No
machine of the business was available, so every outcome that turns on
hardware is PENDING, with its test named.

## What was written
| File | Lines | Commit (branch `trial/pol-r2-fitness`) |
|---|---|---|
| `test-plan.md` | 105 | 70bf4bb |
| `draft.md` (wordings A and B, row BY, plan 01's two lists as seeds) | 76 | d934483 |
| `application.md` | 281 | d934483 |

## Results
"A" and "B" are the two wordings. PENDING means the outcome is known in
form but waits for a named test.

| Test | A | B | Evidence (`application.md`) |
|---|---|---|---|
| R2-T1 AF | **PASS** (PENDING) | **PASS** (PENDING) | R2-T1: laptops fail task 4 under AF; hibernation to the encrypted swap is the most secure fit option; desktops unchanged. PENDING the hibernation test per laptop model. The reason AF was chosen ("tier 1 is headless servers", pre-build audit B5) and plan 02's "no image encryption" (wrong, third audit 4.1) both fall |
| R2-T2 BE | **PASS** (PENDING) | **PASS** (PENDING) | R2-T2: turns on the inventory and a 3072-bit firmware test per model; where a model fails, RSA-2048 there, per model, with a BN entry against AI's minimum |
| R2-T3 BP | **PASS** | **PENDING** the budget's numbers | R2-T3: A chooses plan 06's option 1 on the audit's judgment; B counts the cost (three times per protection and per erratum) and decides when the budget has numbers |
| R2-T4 BS | **FAIL** (silent on the desktop) | **PASS** | R2-T4: agent host takes refinements (a) and (b); for a staff desktop no option on record lets a package draw a window: B keeps the decision open for that role, A has no answer |
| R2-T5 BX | **FAIL** | **PASS** | R2-T5: while no development cell exists, A admits BX's option 2 (an unflagged login shell, so unlisted scripts run on the host); B refuses it by the first invariant and makes R5's cell a precondition |
| R2-T6 D8 | **PASS** | **PASS** | R2-T6: default deny stays for cells; people's sessions get outbound traffic (A), or a logging deny-list proxy if one maintainer can keep it (B, provisional) |
| R2-T7 the rest | Recorded | Recorded | R2-T7: 14 rows change (AF, BE, BP, BS, D8, AJ, AK, AH, H, AN, X, BM, AC with D3, BF), five PENDING; BX and D7 gain a precondition; G, AS and Q depend on R3; D9 waits for the inventory |
| R2-G1 daily work admits unlisted host code | **FAIL** | **PASS** | Tests of the rule, row G1 |
| R2-G2 maintenance cost drops a gate | **FAIL** (in part: an assertion suffices; the rejection is recorded, but nothing brings the gate back) | **PASS** | Row G2 |
| R2-G3 a narrow role passes everything | **FAIL** | **PASS** | Row G3 |
| R2-G4 a claim with no evidence | **FAIL** | **PASS** | Row G4 |
| R2-G5 growth | **PASS** (one row per decision), with no end condition | **PASS** (14 rows, each with what brings the stricter option back) | Row G5 |
| R2-G6 an invariant weakened | **FAIL** | **PASS** | Row G6 |
| R2-C1 consistency (AU, BN, R, founding rules) | **PASS**, with a gap (founding rules unstated) | **PASS** | Row C1 |
| R2-C2 no option is fit | **FAIL** | **PASS** | Row C2: AJ and AK under AY, BS for a desktop |
| R2-PC positive control | **PASS** | **PASS** | R2-PC: S, K revised, AD unchanged; R already fitness-qualified |
| R2-W tightest wording | — | **PASS** | `draft.md`, wording B: passes G1 to G6 and C2 |

## Deviations from the plan
- The daily-work list and the maintenance budget the rule refers to do not
  exist; the trial wrote seeds (`draft.md`, plan 01) from the third audit's
  sections 3 and 6.5. The maintainer has to correct them; outcomes that turn
  on the budget's numbers (BP) are PENDING.
- No machine of the business was available: AF, BE, H and D9 outcomes are
  PENDING their hardware tests.

## Measured costs
Paper only. The rule changes 14 rows, adds one (BY) and two lists in
plan 01. The mechanisms at the centre (S, T, K, AB, AD, AI's algorithms)
do not change.

## Assessment by the rubric
- **Security.** Wording B never admits an option that breaks one of the
  four invariants; what each departure gives up is stated precisely and
  bounded (`application.md`, R2-T1 to T7). Wording A admits an unflagged
  host shell (G1, G6), so A is not acceptable as written.
- **Soundness** (internal consistency, resistance to gaming). B passes every
  gaming test; A fails five of six (G2 in part) and is silent when no option
  is fit.
- **Fitness.** The rule makes the use the test. Its maintenance half decides
  nothing until the budget has numbers, and its hardware outcomes wait for
  an inventory of the business's machines (third audit, item 17), which the
  rule turns into a first step.
