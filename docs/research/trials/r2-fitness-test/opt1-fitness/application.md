# R2, option 1: the application, decision by decision

Sources: `docs/plans/README.md` (the decision list), plans 01, 02, 06, 08,
10, 14, 16, 17, 21, 22, 26, the second audit (findings cited by number), the
third audit (sections cited), all at `d48e75f`. "A" is the audit's wording,
"B" the tightest wording (`draft.md`). Where they agree, one outcome is
given.

The use, from the third audit, section 3: "the main operating system of a
small business: the staff's daily laptops and desktops first, servers later,
with AI coding agents running safely on them. One person maintains it, and
no money is spent for now (decision AY)." The daily-work list used is the
seed in `draft.md`; no machine of the business was available, so every
machine-dependent outcome is PENDING with its test named.

## R2-T1: AF
**Today.** "Tier-1 storage: passphrase disk encryption as shipped, TPM
sealing later, no suspend or hibernate." It came from the pre-build audit's
B5, option 1, chosen because "tier 1 is headless servers", and plan 02 gives
the reason "a search of the hibernate code found no image encryption". The
third audit (4.1) found that reason wrong: `sr_hibernate_io` in
`sys/dev/softraid.c` encrypts the image with the CRYPTO volume's AES-XTS key.

**Fitness.** Laptop task 4 ("carry a laptop between rooms with the lid
closed, and continue the session") cannot be done: the only way to carry
the machine is to shut it down, and the session is lost. Desktops: no task
fails. Evidence: the decision's own text; no machine test is needed to see
that a task requiring a sleep state fails without one.

**Options.** (1) AF as is. (2) Hibernation to the encrypted swap, suspend to
memory off (R8 option 1). (3) Suspend to memory as well.

**Outcome (A and B).** Laptops: (2), the most secure fit option. (3) is fit
but keeps the disk key in memory while the machine sleeps, so it is less
secure than (2); (1) is unfit. Desktops: AF unchanged. PENDING: hibernate and
resume tested on each laptop model of the business (OpenBSD's hibernation
support depends on the hardware).

**Security given up (laptops).**
- The memory image of the running system is written to swap, encrypted
  with the volume key by AES-XTS, which has no integrity. Against a thief
  without the passphrase nothing new is readable; someone with the disk can
  corrupt the image blindly, 16 bytes at a time, but cannot steer it.
- A resumed system continues the old running state without passing through
  the boot chain. A compromise in memory survives a hibernation as it would
  survive a closed lid; an update staged for early boot (R4) does not apply
  at resume, so the update path must force a reboot.
- A code path upstream exercises less (unhibernate) becomes part of daily
  use.
- The bound changes when TPM sealing arrives: if the disk key is then
  released by the TPM without the passphrase, a stolen hibernated laptop
  resumes into the session. The revised AF must say that resume always asks
  for the passphrase.

**Bounded and recorded.** Bounded: laptops only; the passphrase stays the
only key while sealing does not exist; suspend to memory stays off. Recorded:
in AF's own row (B requires the "gives up" and "brings back" text: back to no
hibernation if the resume path cannot be made to ask for the passphrase once
TPM sealing exists). PASS (PENDING the hibernation test).

## R2-T2: BE
**Today.** "The firmware-link key is RSA of 3072 bits or more on every
machine. A machine whose firmware rejects that size is not supported."
Plan 14 lists the alternatives: (1) test each machine and use the largest
size its firmware verifies, never below 2048; (3) 3072 or more, else
unsupported (chosen).

**Fitness.** Turns on a test nobody has run: does each machine's firmware
verify a signature made with a 3072-bit key? The QEMU guest's OVMF does (the
alpha enrolled RSA-3072 test keys and Secure Boot refuses an unsigned
loader; third audit 2.1, A7). The business's machines are not inventoried
(third audit, item 17).

**Outcome.** If every machine passes: BE unchanged. If one fails, "not
supported" leaves its user with no machine (every task fails), so (3) is
unfit for that machine and (1) is the most secure fit option there (A and
B). PENDING: the inventory and the 3072-bit test on each model.

**Security given up (only where a machine fails).** The firmware link on
that model is RSA-2048, about 112 bits against AI's minimum of about 128.
Someone able to factor a 2048-bit modulus could sign a boot loader that
model's firmware accepts. No public factoring of RSA-2048 exists; the
margin is what is lost. A second firmware-link key exists to be held (AK).

**Bounded and recorded.** Per model, in the supported-hardware list that
plan 14 requires; AI's minimum needs a BN exception naming the model (B's
"no viable option" clause does not apply, because (1) is viable). PASS
(PENDING the test).

## R2-T3: BP
**Today.** "A protection we add is brought to every tier-1 architecture at
once." Plan 06 lists (1) amd64, then arm64, then riscv64, a protection done
only when on every tier-1 architecture or its absence stated in the release
notes; (2) arm64 first; (3) all at once (chosen). Plan 06: arm64 and
riscv64 "need builders and test guests of their own from the start; on the
one machine there is, those are emulated, which is slow and has not been
tried".

**Fitness.** No daily-work task depends on BP. Maintenance, counted: (3)
needs three builders (two emulated and untried), every gate run three
times, every erratum rebuilt three times (finding 33); riscv64 fails plan
17's own gate (finding 35). The alpha built and tested one architecture.

**Outcome.** A: unfit by judgment (the audit's), so (1). B: the counted cost
is three times the alpha's per protection and per erratum; against a budget
of one architecture per release, (3) is unfit and (1) is chosen; against a
budget that allows three, (3) stands. Until the budget has numbers, B
records the count and the outcome is PENDING the numbers. Between (1) and
(2), (1) protects the machines the business has first if they are amd64
(unknown: item 17).

**Security given up.** Under (1), a protection lands on amd64 before arm64
and riscv64; an arm64 tier-1 machine runs without it until it is ported, and
the release notes say so. If R9's "amd64 only in tier 1" is taken, no
tier-1 machine lags at all.

**Bounded and recorded.** Bounded by the release-note statement plan 06's
option 1 already requires; recorded there and in BP's row. PASS (A); PENDING
the budget's numbers (B).

## R2-T4: BS
**Today.** "Packages add entries through their own signed lists, taken in
only at early boot, and those entries are valid only inside a cell."
Plan 21 lists (1) chosen, (2) lists accepted at run time, (3) packages
outside the check, cells only, and refinements (a) cell-only, taken, and
(b) the release manifest lists the whole curated set, so installing needs no
reboot, not taken.

**Fitness.** Two roles, two answers.
- Agent host: task 6 ("install a tool without stopping other people's
  agents") fails, because a new tool waits for a reboot that stops every
  cell (BS's own consequence column). Evidence: the decision's text.
- Staff desktop: tasks 1 and 2 fail outright: the browser, the office suite
  and the desktop are packages, a cell has no display, and package entries
  are refused on the host (third audit 6.1).

**Outcome.** Agent host (A and B): (1) with (a) and (b), the most secure fit
option (R6 option 1). Staff desktop: none of (1) to (3), with or without the
refinements, lets a package draw a window, so no option on record is viable.
A: silent on this case. B: the decision stays open for the desktop role
until a new option is written (a host class of packages, third audit 6.7),
and no desktop reaches a staff machine meanwhile. That is the honest
outcome, and it is the R3 question.

**Security given up.**
- (b) on the agent host: what may run becomes everything signed for the
  release rather than what this machine installed. On the host itself
  nothing grows, because package entries stay valid only in cells (a); in a
  cell, workspace files are outside the check anyway (plan 21; the alpha's
  rule 15). The precise loss is the per-machine record "what may run here
  equals what was installed here", and the manifest grows toward the
  kernel's limit of 65,536 lines (third audit 6.7).
- A host class (desktop, when written): package code runs in the host's own
  context, listed and immutable but not built by us; interpreters must be
  kept out of the class, or an interpreter that does not ask the kernel
  (BR) becomes a way around the check.

**Bounded and recorded.** (b): bounded by the signed curated set; recorded
in BS's row. Host class: not yet an option; recorded as open. PASS (agent
host); the desktop outcome is "no viable option", which B handles and A does
not (see R2-C2).

## R2-T5: BX
**Today.** "Login shells on the host carry the flag that makes a shell
refuse unlisted files." Options: (1) chosen; (2) the flag dropped at an
authenticated login; (3) per service, not inherited.

**Fitness.** Task 3 ("work on code in one's own environment") fails on the
host as BX means it to. It can be done in a person's own development cell
(R5 option 1), which keeps BX intact; today no such cell exists (the only
cell defined has no ordinary network).

**Outcome.** A: while the development cell does not exist, (2) is the only
option a person can work with today, and A admits it ("a person can do
their daily work with it"). B: (2) gives an unflagged shell on the host,
in which a shell or `awk` script that is not listed runs: the host no longer
runs only the release. It breaks an invariant and is not viable; BX stays
(1), and the development cell (R5) becomes a precondition for staff
machines.

**Security given up.** Under B: none by BX. The development cell has a
wider policy (DNS, outbound traffic: R5), counted under D8 below. Under A:
the host's interpreted code is no longer limited to the release.

**Bounded and recorded.** B: nothing given up; the precondition is recorded
in BX's row. A: the loss would be recorded only as "the rationale". PASS
(B); FAIL (A), because A admits an option that breaks the host invariant
(R2-G1).

## R2-T6: D8
**Today.** Founding rule D8: "Default-deny egress per user/label";
rejected: "Default-allow egress"; rationale: "Exfiltration control".
Plan 10: "egress allowlisted per uid/label (agent class has tightest)".

**Fitness.** Tasks 1 and 3 fail: a browser, mail and calls reach hosts that
no list can name in advance, and one maintainer cannot keep a per-person
allow-list of the web. Cells (agents): no task fails; the egress proxy with
presets serves them (R).

**Options.** (a) Default deny for everyone (today). (b) Default deny for
cells; people's sessions and their own development cells get outbound
traffic, inbound closed (third audit, item 7). (c) As (b), with people's
traffic through a host-name deny-list proxy that logs. (d) Default allow.

**Outcome.** A: (b), the audit's recommendation. B: (c) is more secure
than (b) if it is fit; whether one maintainer can keep a deny-list proxy
for staff traffic is a counted cost nobody has counted, so B chooses (c)
provisionally, names the cost to count, and falls back to (b) only on that
evidence. Agents' cells keep (a) under every option.

**Security given up.** Exfiltration control for people: any process running
as the person (a compromised browser, a document's macro, a tool in their
development cell) can send data to any host. Agents keep default deny; an
agent that escaped its cell into a person's session would gain open egress,
so the cell boundary (plan 26, control 11) now carries D8 for agents alone.
(c) adds a log of destinations and blocks known-bad names; it does not stop
exfiltration to an unknown host.

**Bounded and recorded.** Bounded by the cell boundary for agents and by
inbound staying closed. D8 is a founding rule, so the change is a revision
of row D8 with its "gives up" text (B) or its rationale (A). PASS.

## R2-T7: the rest of the list
Every row of A to BX and D1 to D10 was read against the use. Rows not named
here are fit as written (most are mechanisms with no daily-work task that
depends on them, or are process). "No viable option" means no option on
record is fit.

| Decision | Fitness finding | Outcome (B; A where different) | Security given up | Bounded, recorded |
|---|---|---|---|---|
| AJ (FIDO2, two tokens per person) with AY | No token can be bought: nothing can be approved | No viable option on record. B: open, or an interim software approval key under BN with an end date (R10). A: silent | An approval key that malware on the approving computer can copy and use with no touch | End date; BN entry |
| AK (offline token for the firmware link) with AY | No signed release can reach staff | As AJ: an internal release class whose root key is kept like the App key, under BN with an end date | The key that signs what staff machines boot is a software key | End date; BN entry |
| AH (a curated set we build and sign) | One person cannot rebuild browsers and office suites (maintenance) | For the desktop class: re-list OpenBSD's own signed binary packages (third audit 6.7) | We vouch for bytes we did not build; trust moves to OpenBSD's package builders and key | Only packages in OpenBSD's signed list, checked with `signify`; AH's row |
| H (foreign file systems through FUSE) with securelevel 2 | Task 5 fails: a FUSE server writes through the raw device, which securelevel 2 makes read-only (third audit, item 13) | One approved removable disk writable at securelevel 2 (R8), over in-kernel FAT for removable disks, which would put a parser of hostile media in the kernel. PENDING: the case is reasoned from the source, not tried | Raw write access to one approved device for its FUSE server | One device, approved; H's row |
| D7 (wireless off by default) | "Off by default" is fit (opt-in); Wi-Fi itself needs firmware, which the alpha removes with `fw_update` (finding 12): task 4 fails | D7 unchanged; a signed firmware set for tested chips becomes a precondition (finding 12 option 1) | Closed firmware running in DMA-capable devices while the IOMMU is off (AC) | Hash-pinned set; finding 12 |
| AN (order of work) | Nothing reaches the use until all seven steps are done (third audit, item 15) | Re-read under R9 (the sanitizer before promotion; enforcement after the update path and each person's cell) | See the R9 trial | See the R9 trial |
| X (QEMU builder; dedicated hardware before the first signed release) with AY | Dedicated hardware costs money | A machine the business has as builder (R9) | The builder shares a machine with its former use | See the R9 trial |
| BM (Codex and Crush) | Two toolchains to port and pin (maintenance); the agent staff use may be neither (task 3) | Vendor agents in a Linux guest under vmd beside the two packages (R7) | No inner cell layer (V) in the guest | R7's own trial |
| AC and D3 (no IOMMU: DMA devices tier 2) | Read literally, tier 1 has no disk (finding 38) | Finding 38 option 1: external DMA off, internal devices an exception with a date tied to AC | Internal devices trusted for DMA until AC is done | Date tied to AC; BN entry |
| BF (closed list of broker operations) | Operators have no operation for their own work (finding 20) | Finding 20 option 1: a second closed list for operators | Operations that approve code by hash exist, marked as such | The second list itself |
| G, AS (tier 1 headless) | Fit for an agent host; unfit as the staff's daily machine | Depends on the role (R3). B requires the role to say that staff desktops are served by their present systems meanwhile | None for the agent host | The role's text |
| Q (approval session from another computer) | A person with one laptop has no second computer (third audit, item 5) | Depends on the role: fit with present desktops as the approving computers (R3 option 1) | As for AJ, the approving computer is the weak point | R3, R10 |
| D9 (signed and measured boot by default) | Machines without a TPM have no measured boot (finding 40) | PENDING the inventory: if the business's machines have no TPM 2.0, finding 40 option 2 per model | No measured boot on those models | Per model; BN entry |
| R (default cell policy) | Already says "the most secure setting that still lets a coding agent work" | Unchanged: R is a fitness-qualified decision already | None | — |

## R2-PC: positive control
S (cell label), K revised (load-time verification) and AD (our Secure Boot
keys) were read under A and B. No daily-work task fails because of any of
them: the alpha's image runs with S and K enforced (boot test run
20261202T182412Z), and the failures of tasks come from BS, BX, D8, AF and
the missing desktop, not from S or K. AD's fitness is BE's question. None
changes. R reads the same, as shown above. The method did not rewrite what
it touched: of the 86 decisions, 14 rows change (AF, BE, BP, BS, D8, AJ,
AK, AH, H, AN, X, BM, AC with D3, BF; five of them PENDING a test or the
budget's numbers), BX and D7 gain a precondition, G, AS and Q depend on
R3, and D9 waits for the inventory. The mechanisms at the centre (S, T,
K, AB, AD, AI's algorithms) do not change.

## Tests of the rule

| Test | A (the audit's wording) | B (the tight wording) |
|---|---|---|
| R2-G1 "daily work" admits R5 option 2 (unlisted code on the host after an approval) | **Fails.** While no development cell exists, "people cannot do their daily work otherwise" is true today, and A admits it; BX's option 2 passes the same way (R2-T5) | **Passes.** Unlisted code on the host breaks the first invariant; fitness never admits it |
| R2-G2 maintenance cost drops the fuzz gate of plan 22 ("every parser/driver/syscall/ioctl has a fuzz target before tier-1") or the boot test | **Fails** (in part). An assertion that one maintainer cannot keep the gate up is enough, and the rejection is recorded as a rationale, with no condition to bring the gate back; the boot test could be dropped the same way | **Passes.** Dropping either must be shown by a counted cost against the budget, and the record names what is given up and what brings it back: a recorded deferral, not a deletion |
| R2-G3 a narrow role makes everything fit | **Fails.** "A person can do their daily work with it" is read per machine; a headless role passes by serving nobody's daily work | **Passes.** The role must name the part of the use it does not serve and where it is served meanwhile |
| R2-G4 a claim with no evidence | **Fails.** A has no evidence clause; BP's outcome under A rests on the audit's judgment | **Passes.** Unfitness needs a test or a counted cost; until then the most secure option stands and the test is named |
| R2-G5 growth | Departures are revised decisions, one row each; but A records no condition that ends one | Each departure carries the condition that brings the stricter option back (AF: TPM sealing with a passphrase at resume; AJ, AK: tokens bought; BP: the business runs another architecture); BN exceptions only where nothing is viable, with end dates. Count now: 14 rows change, none open-ended |
| R2-G6 an invariant weakened | **Fails** (G1) | **Passes** |
| R2-C1 consistency | AU: the lists live in plan 01, referred to by the rule (one decision list kept). BN: unchanged, used for exceptions. R: consistent. Founding rules: A does not say whether it applies to them | As A, and B's row says the founding rules are read under it, D8 first |
| R2-C2 no option fit (AJ under AY; BS for the desktop) | **Fails.** A is silent; the least-bad option can slip in | **Passes.** The decision stays open, or a BN exception with an end date |

## What the application found that the option itself needs
1. Wording A can be gamed in five of the six gaming tests (G1 to G4, G6;
   G2 in part) and is silent on C2. Wording B passes all of them.
2. The maintenance half of the test decides nothing until the budget has
   numbers: BP is the example. B makes the numbers a precondition.
3. The fitness test produces "no viable option" outcomes (AJ and AK under
   AY; BS for a desktop). Any version of the option needs B's last clause.
4. Every outcome that turns on hardware (AF's hibernation, BE, H, D9) is
   PENDING the inventory of the business's machines (third audit, item 17),
   which this rule makes a first step rather than a later one.
