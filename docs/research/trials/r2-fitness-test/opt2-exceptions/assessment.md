# R2, option 2 (keep the rule, record exceptions under BN): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | By analysis: BN names no rule that cannot be excepted, so an entry can break an invariant by design. |
| Ease of implementation | 2 | By analysis: BN must be widened first; 16 entries; ten need a per-machine approval that cannot be made today. |
| Ease of maintenance | 2 | By analysis: entries grow with each laptop model, disk, tool and operation; nothing retires one. |

## How secure the method is
- A paper trial: the entries were written and applied, not run.
- G1 and G6 fail: BN names no rule that cannot be excepted, so an invariant can go (results.md).
- G2, G3 and G4 fail: an entry drops a gate with no end; BN asks for no test (results.md).
- BX's unflagged login shell is refused only while nobody writes the entry (results.md, R2-T5).
- One advantage: the stricter choice stays the shipped default.
- That advantage is lost, because the machine-level approval cannot work today (results.md, R2-X).
- Rated 1: the method allows an invariant to be excepted by design.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +266.
- Commits: three (test plan, draft and application, results). No fault recorded.
- Found while writing: BN covers founding rules only and had to be amended first (results.md, Deviations).
- To adopt: the BN amendment and entries E1 to E16.
- What still does not work: ten entries need an approved operation on each machine; no approval key can exist under AJ and AY (R2-X).
- Rows AF, BP and BS would then describe what does not ship (C1).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Repeated work: a new entry for each laptop model, removable disk, vendor agent and operator operation (G5).
- Repeated work: a review date per entry, with no end condition.
- Repeated work: a per-machine approval for ten entries, once it can exist.
- Keys or secrets added: the approvals would need one; AJ and AY rule it out.
- What breaks without notice: the decision list drifts from what ships; no test catches it.
- Automated test: no.
