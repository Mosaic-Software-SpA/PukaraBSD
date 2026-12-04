# R3, option 2 (the desktop in tier 1 now): results

A paper trial, as the brief asks: no guest was run for this option. The
option was written out (`draft.md`) and applied to the decision list
(`application.md`). Desktop behaviour is measured by three other trials,
whose results this trial did not see; the section "Evidence from the
desktop trials" lists what would confirm or overturn this option.

## What was written
| File | Lines | Commit (branch `trial/pol-r3-desktop-now`) |
|---|---|---|
| `test-plan.md` | 69 | ed51957 |
| `draft.md` (G, AS, BS, AH, Q, D8, AF revised; BY; the threat model) | 32 | 4dbc39a |
| `application.md` | 107 + the use-order note | 4dbc39a, and the commit of this file |

## Results
| Test | Result | Evidence |
|---|---|---|
| R3-T1 changes, complete | **PASS** | `application.md`, R3-T1: 8 rows rewritten or added, at least 6 more rows or plan texts, 8 plans amended (11, 15, 16, 19, 21, 22, 26, the threat model). Among them plan 16's exclusion of DRM (about 6.8 M of the kernel's 10.0 M lines) and plan 22's fuzz gate for DRM |
| R3-T2 work items, no cycle | **PASS** | R3-T2: 14 items, no cycle; the host class (W7) and the update path (W10) are coupled, W7's design first; every item W1 to W13 is on the path to the first machine |
| R3-T3 risks with signs | **PASS** | R3-T3: 7 risks, each with a sign |
| R3-T4 invariants | **FAIL** for the draft as first written, **PASS** after the correction | A browser's JIT makes anonymous memory executable; patch 0101 checks only files executed or mapped as code (`sys_mmap`; `vexec_noexec_later` covers file and device mappings), so the host would run code no list names. The first draft did not record it; the line was added under BS (revised) in 4dbc39a |
| R3-T5 consistency | **PASS**, with the rewrites counted | R3-T5: plan 16 and plan 22 contradict G unless rewritten or excepted; Q's screen depends on an untested VT switch |
| R3-T6 fitness | Recorded | R3-T6: keeps the use's order (desktops first); first machine for anyone at W14, after every item of option 1's path to W6 plus seven more; one image with two package sets |
| R3-PC positive control | **PASS** | S, T, K revised, AB read the same |
| R3-E desktop evidence | **NOT RUN here** | Left to the orchestrator; see below |

## Deviations from the plan
None in the tests. The JIT finding (R3-T4) changed the draft, and the
change is recorded in the commit message and in the application.

## Measured costs
Paper only. Counts: rows changed or added 8 plus at least 6; plans amended
8; work items before the first machine 13 (W1 to W13).

## Evidence from the desktop trials (to be filled by the orchestrator)
The same results as in option 1's file, read the other way. "Confirms"
means it supports this option; "overturns" means it removes a reason for it.
QEMU-only results say nothing about the business's laptops; mark those
lines BLOCKED.

| # | Desktop result to look for | Confirms option 2 if | Overturns it if | Filled in |
|---|---|---|---|---|
| E1 | Does a desktop session start on the alpha image under enforce at securelevel 2, and with which `vexec: refused` lines? | it starts with a host class of packages and nothing else changed | it cannot start without vexec off or a lower securelevel | |
| E2 | Files the desktop set adds to the list (limit 65,536 lines) | a few thousand | a large share of the limit | |
| E3 | VT switch to a broker-owned screen while the compositor runs | works reliably | fails: Q's revision fails, and approvals need another computer | |
| E4 | Firefox ESR under enforce: refusals; `wxallowed`; executable anonymous memory | runs, with only the recorded JIT departure | refused, or needs a wider exception | |
| E5 | DRM driver and firmware the test machine needs | no extra firmware; driver fine at securelevel 2 | firmware must be fetched, or the driver misbehaves | |
| E6 | Steps, time and reboots to take one Firefox ESR security release into a signed image | the base path carries it, no extra reboot | extra reboots or manual steps each release | |
| E7 | The daily-work tasks (R2's seed list) on a real laptop | most pass | several fail (W13 grows) | |
| E8 | Can a cell beside the desktop session reach the display or the person's input? | it cannot, with no special configuration | it can | |
| E9 | Laptop of the business, or QEMU only? | — | — | |

## Assessment by the rubric
- **Security.** Gives up more inside tier 1 than option 1: DRM enters the
  tier-1 kernel without the fuzz gate plan 22 requires (or with a BN entry);
  the browser's generated code runs on the host unchecked (recorded); under
  the X11 fallback any client reads every other client's input and screen;
  people's egress opens (D8 revised); a cell escape lands beside a session
  with open egress. Each is recorded by the draft, none is bounded by a test
  yet.
- **Soundness.** Consistent once plans 16 and 22 are rewritten (R3-T5), but
  it rests on two untested mechanisms (the VT switch for Q, a host class the
  kernel does not have) and on a coupled pair of designs (W7, W10). The
  draft needed a correction to record what the host would run (R3-T4).
- **Fitness.** One system for everything, in the use's order. Nothing
  reaches anyone until W14, and the maintainer carries two package sets, the
  second following browser and office releases from the first release.
