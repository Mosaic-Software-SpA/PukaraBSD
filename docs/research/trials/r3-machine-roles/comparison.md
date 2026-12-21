# R3, machine roles: comparison

Both options were tried on paper, on the same tests (R3-T1 to T6, R3-PC),
against the decision list at `d48e75f`. Desktop behaviour is measured by
three other trials whose results this trial did not see.

| Option | Branch | Draft and application | Results |
|---|---|---|---|
| 1. Two roles: tier 1 is the agent host; a desktop plan starts when R4 and R5 work | `trial/pol-r3-two-roles` | 2d37857 | 1984b76 (`docs/research/trials/r3-machine-roles/opt1-two-roles/results.md`) |
| 2. The desktop in tier 1 now | `trial/pol-r3-desktop-now` | 4dbc39a | 25e8d5a (`.../opt2-desktop-now/results.md`) |

## Verdict
**Option 1, provisionally.** It keeps the tier-1 invariants with no new
departure inside tier 1, and it is consistent with fewer changes. Option 2
gives up more inside tier 1 and rests on two mechanisms nobody has tested.
The verdict is provisional because the desktop trials can remove option 2's
untested parts (below); they cannot remove its security costs, which come
from the design, not from a test.

## By the rubric
| | Option 1 | Option 2 |
|---|---|---|
| Security | The agent host keeps the four invariants (with R11's gaps, on the path). Present desktops stay outside PukaraBSD and become the approving computers, with software keys while R10 lasts: recorded in BY and the threat model | Inside tier 1: DRM (about 6.8 M of the kernel's 10.0 M lines) without plan 22's fuzz gate; a browser's JIT code runs on the host unchecked, since patch 0101 checks files only (found by R3-T4; the first draft missed it); under X11 any client reads the others' input and screen; people's egress opens; a cell escape lands beside a session with open egress |
| Soundness | Consistent after 3 rewritten rows, 1 new row, a plan stub; 12 work items, no cycle | Consistent after 8 rewritten or new rows, 6 more, 8 plans; 14 items, no cycle, but the host class and the update path are coupled; relies on an untested VT switch (Q) and a host class the kernel lacks |
| Fitness | First useful machine (the agent host) after 6 items; but the use puts "laptops and desktops first", which this option inverts; staff wait for plan 27 | Keeps the use's order; nothing reaches anyone until 13 items are done; two package sets, the second following browser and office releases |

## Evidence from the desktop trials (never filled in)
This section was left for the orchestrator and not filled in. The desktop trials ran separately: their results are under [desktop](../desktop/). The verdict above does not use them.
The nine results each option's file lists (E1 to E9). The ones that can
change the verdict:
- **E1** (the session starts under enforce with a host class and nothing
  else), **E3** (the VT switch to a broker-owned screen works), **E8** (a
  cell beside the session cannot reach the display or input). All three
  favourable remove option 2's untested parts; any one unfavourable confirms
  option 1.
- **E4** (the browser under enforce): if it needs more than the recorded JIT
  departure, option 2's security cost grows.
- **E7** (daily-work tasks on a real laptop) and **E6** (update cost) decide
  how long option 2's path is; they bear on fitness only.
- **E9**: QEMU-only results are not evidence for the business's laptops.
Even with E1 to E8 favourable, DRM without the fuzz gate and the unchecked
JIT code remain; option 2 would then be the fitter option with a larger,
recorded security cost, and the choice between them is the maintainer's
under R2's rule.
