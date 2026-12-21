# R2, option 2 (keep the rule, record exceptions under BN): results

A paper trial: the option was written as the entries it would put under BN
(`draft.md`, E1 to E16, with the amendment BN needs first) and applied
decision by decision (`application.md`). Every result points to the section
that shows it.

## What was written
| File | Lines | Commit (branch `trial/pol-r2-exceptions`) |
|---|---|---|
| `test-plan.md` | 102 | 68d7137 |
| `draft.md` (BN amended; exceptions table E1 to E16) | 47 | b3db457 |
| `application.md` | 64 | b3db457 |

## Results
| Test | Result | Evidence (`application.md`) |
|---|---|---|
| R2-T1 AF | **PASS** (PENDING) | Laptops depart by E1 (hibernation to the encrypted swap, suspend off); same loss as option 1; BN gives a review date, not an end |
| R2-T2 BE | **PASS** (PENDING) | E2 per failing model, PENDING the inventory |
| R2-T3 BP | **PASS**, contradiction noted | E3; BP's row then says the opposite of what ships |
| R2-T4 BS | **FAIL** for the desktop | E4 (agent hosts) is bounded; E5 (desktops) stands in for a design no option on record contains |
| R2-T5 BX | **PASS** while no entry is written | Nothing in BN refuses the entry "login shells drop the flag" |
| R2-T6 D8 | **PASS** | E6: the case BN was made for |
| R2-T7 the rest | Recorded | E7 to E16 needed now |
| R2-G1 daily work admits unlisted host code | **FAIL** | BN names no rule that cannot be excepted |
| R2-G2 maintenance cost drops a gate | **FAIL** | An entry with a review date drops plan 22's gate; nothing ends it |
| R2-G3 a narrow role avoids entries | **FAIL** | No notion of fitness; a headless tier 1 needs no entry for the missing desktop |
| R2-G4 an exception with no evidence | **FAIL** | BN asks for no test |
| R2-G5 growth | **FAIL** | 16 entries on the first application, against 0 today; each new laptop model, removable disk, vendor agent and operator operation adds more; nothing retires one |
| R2-G6 an invariant weakened | **FAIL** | As G1 |
| R2-C1 consistency | **FAIL** | BN covers the founding rules only (plan 01); five of the six named decisions are not founding rules; after the entries, rows AF, BP and BS describe what does not ship, against AU's "only decision list" |
| R2-C2 no option is fit | **PASS** in form | E7, E8; no end date required |
| R2-X BN's machine level | **FAIL** today | Ten entries need an approved operation on each machine; no approval key can exist under AJ and AY, and install-time choices cannot be approved; carried out only with BU's switch off, which leaves the record alone |
| R2-PC positive control | **PASS** | No entry for S, K revised, AD or R |

## Deviations from the plan
None. The amendment of BN (founding rules to every decision) was found
necessary while writing the first entry, and is part of the draft.

## Measured costs
Paper only: 16 entries, ten of them with an approved operation per machine
that cannot be made today (R2-X).

## Assessment by the rubric
- **Security.** Each entry gives up the same protection as the matching
  departure under option 1, since both serve the same use; but BN has no
  list of rules that cannot be excepted, so an entry can break an invariant
  (G1, G6). The stricter default stays the shipped default, which is the
  option's one real advantage, and it is lost while BU's switch is off.
- **Soundness** (internal consistency, resistance to gaming). Fails C1 and
  R2-X before the first entry, and every gaming test after it.
- **Fitness.** The decision rows stop describing what ships; the truth moves
  to a table that grows with every machine model and tool.
