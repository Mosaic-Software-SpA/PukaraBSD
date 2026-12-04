# R3, option 1 (two machine roles): results

A paper trial, as the brief asks: no guest was run for this option. The
option was written out (`draft.md`) and applied to the decision list
(`application.md`); every result below points to the section of the
application that shows it. Desktop behaviour is measured by three other
trials, whose results this trial did not see; the section "Evidence from
the desktop trials" lists what they would have to show to confirm or
overturn this option.

## What was written
| File | Lines | Commit (branch `trial/pol-r3-two-roles`) |
|---|---|---|
| `test-plan.md` | 69 | 62fb4ec |
| `draft.md` (row BY, G, AS, the threat model, plan 27's stub) | 28 | 2d37857 |
| `application.md` | 99 + the use-order note | 2d37857, and the commit of this file |

## Results
| Test | Result | Evidence |
|---|---|---|
| R3-T1 changes, complete | **PASS** | `application.md`, R3-T1: 3 rows rewritten (G, AS, Q), 1 new row (BY), 1 plan stub (27), `THREAT_MODEL.md` amended; AG, AJ and AN gain urgency. Checked against the third audit's 6.7, 7.5, section 3 and a full read of A to BX and D1 to D10 |
| R3-T2 work items, no cycle | **PASS** | R3-T2: 12 items; first useful machine (the agent host) at W6, first PukaraBSD desktop at W12. The TPM driver for R4's rollback floor is unplaced; finding 3's option 3 (a BN entry) lets R4 proceed |
| R3-T3 risks with signs | **PASS** | R3-T3: 6 risks, each with an observable sign |
| R3-T4 invariants per role | **PASS**, one departure recorded | R3-T4: the agent host keeps the four invariants as the alpha does, with R11's gaps; present desktops approve agents' requests, with software keys while R10 lasts, a departure from Q's independent trusted path, recorded in row BY and `THREAT_MODEL.md` |
| R3-T5 consistency | **PASS** | R3-T5: G, AS, `THREAT_MODEL.md`, plan 16 and BS agree after the draft |
| R3-T6 fitness | Recorded (not pass/fail) | R3-T6: the option inverts the use's order ("laptops and desktops first, servers later"); its first machine is the agent host, reached from present desktops; one image and one package set until plan 27 starts |
| R3-PC positive control | **PASS** | S, T, K revised, AB read the same |
| R3-E desktop evidence | **NOT RUN here** | Left to the orchestrator; see below |

## Deviations from the plan
None in the tests. One addition after the first draft: the note in R3-T6
that the option inverts the use's order, found while writing option 2's
results.

## Measured costs
Paper only. Counts: rows changed 3, new rows 1, plans touched 2 (16 by a
pointer, 27 new), work items before the first useful machine 6 (W1 to W6),
before the first PukaraBSD desktop 12.

## Evidence from the desktop trials (to be filled by the orchestrator)
Each line is a result a desktop trial can report. "Confirms" means it
supports this option over option 2; "overturns" means it removes a reason
for this option. Results from QEMU alone say nothing about the business's
laptops (drivers, firmware, sleep); mark those lines BLOCKED.

| # | Desktop result to look for | Confirms option 1 if | Overturns it if | Filled in |
|---|---|---|---|---|
| E1 | Does a desktop session start on the alpha image under enforce at securelevel 2, and with which `vexec: refused` lines? | it starts only after package entries are made valid on the host, or not at all without vexec off or a lower securelevel | it starts with a host class of packages and nothing else changed | |
| E2 | How many files the desktop set adds to the verification list (the kernel takes at most 65,536 lines) | the count is a large share of the limit, or the list's load time grows visibly | the count is small (a few thousand) | |
| E3 | Can the console switch to a screen the broker owns while the compositor runs (Q's approval screen)? | it cannot (approval then needs another computer, which is this option's design) | it can, reliably, under the chosen desktop | |
| E4 | Does Firefox ESR run under enforce; does it need `wxallowed` or executable anonymous memory? | it is refused, or needs an exception beyond the recorded JIT departure | it runs with no exception except the JIT departure | |
| E5 | Graphics on the test machine: which DRM driver and which firmware files it needs | firmware must be fetched (`fw_update`) or the driver misbehaves under securelevel 2 | a driver works without extra firmware | |
| E6 | Steps, time and reboots to take one Firefox ESR security release into a signed image | more than one reboot per release, or manual steps each time | it goes through the same path as base, with no extra reboot | |
| E7 | The daily-work tasks (R2's seed list): mail, web, a video call with camera and headset, office documents, PDF, a password manager, a USB disk, sleep, Wi-Fi | several fail, so option 2's laptop work (W13) is long | most pass on a real laptop | |
| E8 | Can a cell running beside the desktop session reach the display (the Wayland socket or the X display) or the person's input? | it can: the desktop needs design work before it is safe beside agents | it cannot, with no special configuration | |
| E9 | Was the desktop run on a laptop of the business, or only in QEMU? | — | — | |

## Assessment by the rubric
- **Security.** The agent host keeps the four invariants, with the gaps R11
  lists, which are on the path (W2). What the option gives up is outside
  PukaraBSD: staff desktops keep their present security, and as approving
  computers they become part of PukaraBSD's threat model, with software
  approval keys while R10 lasts (malware on an approving computer can
  approve). Recorded in BY and the threat model.
- **Soundness.** Internally consistent after the draft (R3-T5); no work
  item depends on a later one (R3-T2). Untested parts: none of the option's
  claims needs a desktop to work, which is its point.
- **Fitness.** The first useful machine comes at W6 instead of W14. But it
  is not what the use puts first: staff wait for plan 27 for a PukaraBSD
  desktop. Whether that wait is acceptable is the business's judgment, not a
  test result.
