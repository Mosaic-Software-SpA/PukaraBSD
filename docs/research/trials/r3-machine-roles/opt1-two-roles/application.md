# R3, option 1: the application

Sources: the decision list and plans at `d48e75f`, `THREAT_MODEL.md`, the
second audit (findings by number), the third audit (sections 3, 5, 6, 7).

## R3-T1: decisions and plans that change
Completeness was checked against the third audit's 6.7 ("Decisions to
revise": G, BS, AH, AS, Q, R, BM, C and the licensing list), 7.5 and the
items of section 3, then against a full read of A to BX and D1 to D10.

| Decision or plan | Change under option 1 | Source of the change |
|---|---|---|
| G | Rewritten: graphics and desktop belong to the staff desktop role, with a start condition (draft) | Third audit, item 1 and 6.7 |
| AS | "Tier 1, the agent host"; remote models by default | 6.6, 6.7 |
| `THREAT_MODEL.md` | Roles named; present desktops in scope as the approving side | Q path 1 runs on "a separate approval session" from another computer |
| New row BY and plan 27 | The two roles and the desktop plan's start condition | The option itself |
| Q | Path 1 (separate approval session) runs from the person's present computer; path 2 (reserved console) moves to plan 27 | Item 5; 6.3 (VT switching unverified) |
| AG | Becomes urgent: the administration `sshd` and the broker-only approval endpoint are how people reach the agent host (only one `sshd` exists, third audit 1.3) | Item 5; R3's "administered from other computers" |
| AJ with AY | Interim software approval keys (R10) live on present computers, outside PukaraBSD | R10; item 5 |
| D8 | On the agent host: unchanged for agents' cells; people do not browse from the agent host. The person's own cell there needs outbound traffic (R5) | Item 7 |
| BS | No host class needed on the agent host; refinement (b) is R6's question | 6.1; R6 |
| AH, C and the licensing list | Unchanged for tier 1: no desktop packages; moved to plan 27 | 6.7 |
| AF, D7, H | Unchanged for the agent host (fixed hardware); laptops move to plan 27 | Item 6 |
| AN | The path to the agent host runs first; plan 27 after R4 and R5 | Item 15 |
| Plan 16 | Unchanged for tier 1 (DRM out); points to plan 27 | Plan 16, "Graphics" |
| Plan 19, installer (section 7) | Unchanged: a text installer for the agent host; the graphical setup is plan 27's | 7.3 |
| Unchanged on purpose | BX, R, BM, AQ, BL (their own trials, R5, R7, R12), S, T, K revised, AB, AD (R3-PC) | — |

Count: 3 rows rewritten (G, AS, Q), 1 new row (BY), 1 new plan stub (27),
`THREAT_MODEL.md` amended, 3 rows gain urgency or a dependency (AG, AJ, AN);
everything desktop-specific moves to plan 27 unchanged.

## R3-T2: work items in order, and what blocks what

| # | Work item | Blocked by |
|---|---|---|
| W1 | R1: the gate's checks mean what they say | nothing |
| W2 | R11: list and flag `/bsd`, loader verifies the kernel, list loaded early and failing closed, privileged groups, a lasting record of refusals | W1 (each fix proven by the gate) |
| W3 | Join the agent services: every cell through the egress proxy (finding 15), the broker's other 8 workers, the second `sshd` (AG) | W1 |
| W4 | Agents people use: R6 (no reboot per tool), R7 (Codex and Crush packages; vendor agents in a guest) | W3 |
| W5 | R10: interim approval keys and an internal release class, each under BN with an end date | nothing technical; a decision |
| W6 | **First useful machine: the agent host**, reached from present desktops | W2 (promotion), W3, W4, W5 |
| W7 | R4: the update path (early-boot stage; rollback floor, which needs the TPM or a BN entry, finding 3) | W1 |
| W8 | R5: each person's own cell (AB's workspace file system, the cell's wider policy) | W3 |
| W9 | Enforcement on a machine staff depend on | W7, W8 (third audit, item 15) |
| W10 | Plan 27 written (a decision; can be written any time) | nothing |
| W11 | Plan 27 starts: the desktop test on the business's laptops, host class (BS), re-listing (AH), drivers, approval screen, laptops, people's egress | W7, W8 working; W10 |
| W12 | **First PukaraBSD desktop** | W11 |

Cycle check: no item depends on a later one. Unplaced items on the path: the
TPM driver (for W7's rollback floor) is in no step (finding 34); W7 can
proceed with finding 3's option 3 (a BN entry for machines without rollback
protection). AK's token is replaced by W5 meanwhile. **PASS.**

## R3-T3: risks

| Risk | Endangers | What would show it |
|---|---|---|
| The approving computer is a present desktop whose integrity PukaraBSD does not control; with software keys (W5) malware there can approve agents' requests | Approvals (D4, Q) | Approvals in the broker's journal that the person did not make; any malware finding on a present desktop |
| Staff stay on present systems longer; their daily security is whatever those give | Daily work's security, outside the project | No PukaraBSD desktop a stated time after W6 |
| Plan 27's start condition never comes (R4 or R5 stall) | The desktop at all | W7 or W8 not working when W6 ships |
| Two roles drift apart: two profiles to build, sign and test | The maintainer's time | Steps per release rising when plan 27 starts |
| The agent host is reached over the network (`sshd`, approval endpoint) | A new listening service on tier 1 | AG's instances on and reachable; their logs |
| The desktop designed later finds the agent host's choices (BS, Q) do not fit it | Rework | Plan 27 reopening BS or Q |

## R3-T4: invariants on each role
- **Agent host:** keeps the four as the alpha does, with the gaps R11 lists
  (W2): the host runs only the release once `/bsd` is listed and the list
  fails closed; package entries stay cell-only; secrets stay in the proxy.
- **Staff desktop:** not built; no departure yet.
- **Present desktops:** not PukaraBSD; they enter only as the approving
  computer. That is a departure from Q's "independent trusted path" for as
  long as W5's software keys are used, and the draft records it (the row's
  consequence column and `THREAT_MODEL.md`). **PASS** with the recorded
  departure.

## R3-T5: consistency
G, AS, `THREAT_MODEL.md` and plan 16 agree after the draft (tier 1 headless;
desktop in plan 27). Q's path 1 already assumes another computer. BS is
consistent (no host packages on the agent host). AN gains a path that
reaches a useful machine before step 3, which is R9's question. **PASS.**

## R3-T6: fitness
- The use puts "the staff's daily laptops and desktops first, servers
  later" (third audit, section 3). Option 1 inverts that order: its first
  machine is a headless agent host, which serves the use's last clause
  ("AI coding agents running safely") first. The draft says where the
  desktops are served meanwhile (present systems), which is what R2's
  tight wording asks of a role that does not serve part of the use.
- A person's daily work stays on their present desktop throughout; the
  first PukaraBSD machine they use daily is the agent host (W6), from that
  desktop; their own PukaraBSD desktop comes at W12.
- The maintainer builds, signs and updates one image and one package set
  (the agent host's: the agents and their toolchains) until W11, then two
  profiles.

## R3-PC: positive control
S, T, K revised and AB read the same: none depends on whether a display
exists. **PASS.**
