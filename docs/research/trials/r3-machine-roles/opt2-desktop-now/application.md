# R3, option 2: the application

Sources: the decision list and plans at `d48e75f`, `THREAT_MODEL.md`, the
second audit (findings by number), the third audit (sections 3, 5, 6, 7).

## R3-T1: decisions and plans that change
Completeness was checked against 6.7 (G, BS, AH, AS, Q, R, BM, C and the
licensing list), 7.5 and section 3's items, then a full read of A to BX and
D1 to D10.

| Decision or plan | Change under option 2 | Source |
|---|---|---|
| G | Desktop and graphics drivers in tier 1 (draft) | 6.1, 6.7 |
| AS | Not headless; remote models by default | 6.6, 6.7 |
| `THREAT_MODEL.md` | The window system, browser and office suite in scope | 6.3, 6.5 |
| Plan 16 | DRM (about 6.8 M of the kernel's 10.0 M lines, "the largest source of bug-class commits") enters the default kernel for the supported machines | Plan 16, "Graphics" |
| Plan 22 | "Every parser/driver/syscall/ioctl has a fuzz target before tier-1" now covers DRM: either the gate is met for DRM or it needs a BN entry | Plan 22, "Decisions" |
| AC, D3 | The IOMMU gate matters more: GPUs are DMA-capable | Plan 16; finding 38 |
| BS | A host class of packages (draft) | 6.1, 6.7 |
| Plan 21 | Host-class entries in the kernel's list (at most 65,536 lines, third audit 6.7); the interpreter rule (BR) must keep interpreters out of the host class | 6.7; BR |
| AH | Re-listing OpenBSD's binary packages for the desktop class | 6.7 |
| C and the licensing list | A licence class for packages in the release | 6.7 |
| Plan 15 | The desktop set updated through the update path from the first release (Firefox ESR, LibreOffice, Thunderbird) | Section 3, item 2; R3's "against" |
| Q | The reserved console screen as the approval screen; VT switching needed | 6.3, 6.7, 7.5 |
| D8 | People's sessions get outbound traffic | Item 7 |
| AF, D7, H | Laptops: hibernation, Wi-Fi firmware, an approved removable disk | Item 6, item 13, R8 |
| BX with R5 | People's own work in their own cell on the same machine | R5 |
| R | Name the `wxallowed` workspace (Codex) | 6.4, 6.7 |
| Plan 26 | Control 4's "other sessions' windows/keystrokes/screens" becomes live; "the agent has no window" | 6.3 |
| Plan 19 and the installer (section 7) | Desktop sets or packages at install; a graphical first-boot setup; xenodm's question | 7.2, 7.3 |
| Plan 11 | Wi-Fi on laptops: WPA3 is not negotiated by OpenBSD (finding 39) | Finding 39 |
| Unchanged on purpose | S, T, K revised, AB, AD (R3-PC) | — |

Count: 8 rows rewritten or added (G, AS, BS, AH, Q, D8, AF, BY), at least 6
more rows or plan texts (C and licensing, R, D7, H, AC with D3, plan 22's
gate for DRM), 8 plans amended (11, 15, 16, 19, 21, 22, 26 and the threat
model).

## R3-T2: work items in order, and what blocks what

| # | Work item | Blocked by |
|---|---|---|
| W1 | R1: the gate | nothing |
| W2 | R11 security items | W1 |
| W3 | Join the agent services (proxy, broker, second `sshd`) | W1 |
| W4 | Agents (R6, R7) | W3 |
| W5 | R10: interim keys, internal release class | a decision |
| W6 | The desktop test on the business's laptops (labwc, then Xfce) | laptops available (item 17) |
| W7 | The host class: list format, the kernel's validity rule for host entries, interpreters excluded (BS, plan 21) | W1; W6 (which packages) |
| W8 | Re-listing pipeline for the desktop class (AH), from OpenBSD's signed package list | W7 |
| W9 | Graphics drivers in the default kernel; IOMMU (AC); DRM's fuzz gate or its BN entry | W6 (which hardware) |
| W10 | R4: the update path, for base **and** the desktop set from the first release | W1, W7 (the update path must carry host-class entries) |
| W11 | R5: each person's own cell, on the desktop machine | W3 |
| W12 | Q's approval screen (VT switching under the chosen desktop) | W6 |
| W13 | Laptops: AF hibernation, D7 Wi-Fi firmware set, H removable disk, D8 people's egress | W6, W1 |
| W14 | **First machine for anyone: the desktop with agents** | W2, W4, W5, W7 to W13 |

Cycle check: none, but W7 and W10 are coupled (the update path's format
must carry the host class, and the host class must be updatable), so W7's
design comes first. Unplaced: the TPM driver (rollback floor, finding 3),
as in option 1. **PASS** (no cycle), with the longest path of the two
options: every item W1 to W13 is on the path to the first machine.

## R3-T3: risks

| Risk | Endangers | What would show it |
|---|---|---|
| DRM in the tier-1 kernel, without the fuzz gate plan 22 requires | The kernel's attack surface | A DRM erratum; the gate's BN entry |
| Under X11 (the fallback) an agent with a window, or any client, reads the person's keystrokes and screen; under Wayland, young support and no verified VT switching (Q's screen) | Approvals; the person's secrets | The desktop test (W6) choosing Xfce; VT switching failing |
| The browser's release cadence: Firefox ESR ships security releases every few weeks; each is re-listed, signed and (under BS) taken in at the next boot | The maintainer's time; time to fix (finding 33) | Steps and reboots per month after the first release |
| Run-time code: a browser's JIT makes anonymous memory executable. Patch 0101 checks files executed or mapped as code, and its `mprotect` rule covers file and device mappings only (`sys_mmap`, `vexec_noexec_later`), so JIT code is never checked | "The host runs only the signed release" weakens to "only signed files, plus code that signed programs generate" | Present in any JIT browser; a rule that refused it would break the browser instead (third audit 4.2: the `mprotect` rule "can break programs") |
| The kernel's list limit (65,536 lines) with a desktop set | The host class itself | The count of listed files in W7 |
| Agents' cells beside the person's session on one machine; with D8 revised, a cell escape lands in a session with open egress | Exfiltration | Any cell-boundary finding (2.4 lists open ones) |
| Nothing reaches the business until W14 | Daily use | The audit's own "against" |

## R3-T4: invariants
One role. "The host runs only the signed release" holds only if the host
class is in the signed release and the browser's generated code is accepted
as a named departure; "nothing unverified persists" holds for files, not for
browser extensions and profiles, which are data the browser runs; secrets
stay out of agents' reach if the cell boundary holds beside a desktop
session; failures fail closed if the host-class list failing to verify stops
the desktop, not the boot's enforcement. The draft as first written did
not name the JIT departure: a FAIL of that draft. The line was then added
under BS (revised) in `draft.md`, so the departure is recorded. **PASS**
after the correction.

## R3-T5: consistency
After the draft, G, AS, `THREAT_MODEL.md` and BS agree. Plan 16's
"Graphics" section and plan 22's gate contradict G unless rewritten or
excepted (counted above). Q's reserved screen depends on a test (VT
switching). AN still says the installer and verified boot come last, while
the desktop needs both. **PASS** with the plan 16 and 22 rewrites counted.

## R3-T6: fitness
- Option 2 keeps the use's order ("the staff's daily laptops and desktops
  first, servers later", third audit, section 3): the first machine is
  a staff desktop.
- A person's first PukaraBSD machine is their own desktop, with agents, at
  W14; until then they use their present system, as under option 1, but for
  longer (W14 comes after every item of option 1's W6 path plus W6 to W13).
- The maintainer builds, signs and updates one image with two package sets
  (the agents' and the desktop's), the second following browser and office
  releases.

## R3-PC: positive control
S, T, K revised and AB read the same. **PASS.**
