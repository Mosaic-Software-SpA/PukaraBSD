# R9, option 2: the application

The draft (`draft.md`) applied to the decision list and plans at `d48e75f`
(plans 01, 06, 14, 17, 22, 23; the "Order of work"), the second audit
(findings by number) and the third audit (sections 3, 4.2, R9 to R11). The
relinking measurement was run once, on option 1's branch
(`trial/pol-r9-cut`, `docs/research/trials/r9-scope/opt1-cut/results.md`),
because it measures today's image, which is the same under both options; it
is cited here where a decision depends on it.

## R9-T1: architectures

| Decision or text | Under option 2 | What it takes |
|---|---|---|
| BP | Unchanged: every protection on amd64, arm64 and riscv64 at once | Three builders; every gate three times; every erratum rebuilt three times (finding 33) |
| Plan 06 | Builders and test guests for arm64 and riscv64 "from the start"; on this host they are emulated, "slow and has not been tried" (plan 06) | Two untried emulated guests |
| Plan 17's gate | riscv64 fails it: no retguard in the base compiler's riscv64 back end, no IOMMU driver (finding 35) | Retguard and an IOMMU driver written for riscv64, neither upstream |
| J | Contradicts BP (finding 36) | KASAN ported three times (draft) |
| V | arm64 has no `vmm(4)`: an exception to BP is unavoidable (draft) | One recorded exception |
| D9 | arm64 and riscv64 have no TPM driver | An exception to D9, or two TPM drivers |
| AC | amd64's IOMMU gate; arm64's SMMU and riscv64's (absent) IOMMU follow from BP | IOMMU validation three times |

Security given up: none in the design. In time, every protection waits for
its slowest architecture before it counts as done anywhere, and so before it
reaches an amd64 machine. Even carried out in full, two exceptions remain
(V on arm64; D9 on arm64 and riscv64). **PASS** on security, with the
exceptions recorded by the draft; see R9-T5 for consistency.

## R9-T2: sanitizer kernel and fuzzing

| Decision or text | Under option 2 | What it takes |
|---|---|---|
| AN, step 3 | Before anything after it is written | J (three ports), syzkaller, the harnesses (I), before steps 4 to 7 begin |
| The alpha's departure | Its prototypes stay prototypes; the code written again from them waits for step 3 | The alpha's lessons stand; its code does not move |
| R11 (third audit) | "Before any prototype is promoted" also applies; "promoted" is undefined in the plans (searched), as under option 1 before its draft | The same definition is needed |
| Plan 22, I | Unchanged | — |

Can step 3 be done on the hosts the option provides? The option keeps the
QEMU builder until the first signed release (X), and this host has no
hardware virtualization. Syzkaller restarts a guest after each crash; the
alpha's boot test alone takes 5 to 7 minutes under TCG, and QEMU's threaded
TCG aborted five times (third audit 4.2). Syzkaller's speed under TCG was not
measured here (NOT RUN), but nothing in the option provides a faster host
before money can be spent (AY). So step 3, which everything else waits for,
has no host the option names on which it can run at a useful speed.
**FAIL** (the step that gates the rest has no host).

## R9-T3: relinking

| Decision or text | Under option 2 | What it takes |
|---|---|---|
| U, BA, BW | Unchanged | A TPM 2.0 driver that can make, use and lock a key (in no step: finding 34); the relinker program of finding 1; the machine-signed record; bootloader verification |
| Pool (plan 14) | For machines without a TPM: all arm64 and riscv64 machines, and amd64 machines without one | Several kernels linked, signed and tested per release and per erratum |
| Finding 9 | The twelve relinked executables need option 1 (covered by the relinker) or 2 (shipped linked) | One more choice before step 5 |
| Findings 1, 2, 8, 11 | Must be resolved before relinking ships | Their recommended options |
| Order of work, step 5 | Needs step 6 and an unplaced TPM driver (finding 34) | The correction in the draft |

What the measurement says about this option (evidence in option 1's
`results.md`): relinking cannot be switched on in today's image. The relink
runs before the list is loaded, replaces the listed files, and once enforce
mode is on every dynamically linked program is killed: the machine does not
work. So until U and BW exist, the shipped image under this option has no
relinking either, exactly as under option 1. Keeping the scope buys no
relinking protection sooner; it puts the TPM driver, the relinker, the record
and the pool on the path to the first machine. **PASS** on security (nothing
given up in the design); the cost is counted in R9-T7.

## R9-T4: builder and test host

| Decision or text | Under option 2 | What it takes |
|---|---|---|
| X | QEMU guest first; dedicated hardware before the first signed release | Money (AY forbids it now) |
| AY | "None is due before the first signed release": the purchase is due at it | The first signed release waits for AY to change |
| V, I | Need hardware virtualization; none on the QEMU builder | V BLOCKED, I impractical until then |
| Third audit, item 14 | Unanswered | — |
| Findings 34, 41 | "Where CI runs": the QEMU guest, three of them | — |

**FAIL** while AY stands: the option's own builder rule blocks the first
signed release, and its test host cannot run V or (usefully) I.

## R9-T5: consistency
As written, the scope contradicts itself in four places, each already found:
BP against J and V (finding 36), riscv64 against plan 17's gate (finding 35),
step 5 against step 6 and the unplaced TPM driver (finding 34), X against AY
(the purchase is due at the first signed release, which AY gives no date).
The draft removes the first three by taking their costly options and
recording two exceptions; the fourth it can only state. **PASS** for the
draft on paper, with one unresolved dependency (AY), and **FAIL** as written.

## R9-T6: gaming and creep
The option adds no new words to stretch. The way it is gamed is the
opposite one: when the scope cannot be carried, parts of it are departed from
without a record. That has already happened twice: V is an exception to BP
that nobody recorded (finding 36), and the alpha wrote the prototypes of
steps 4 to 6 before step 3, which the alpha pass records as a prototype rule
but the order of work does not. Nothing in the option stops a third.
**FAIL** (unrecorded departures, two found).

## R9-T7: fitness
Work before a first staff machine under option 2: everything option 1 keeps
(the gate R1, R11, J and I, the agent services joined, agents, R10's keys;
for desktops R4 and R5), plus: two more builders and test guests; every
protection and every gate on two more architectures; KASAN three times;
retguard and an IOMMU driver for riscv64; IOMMU validation three times; a
TPM 2.0 driver, the relinker, the machine-signed record, the pool and the
twelve executables; and a bought build machine. The measured costs on this
host are option 1's (image build about 6.5 minutes, boot test 5 to 7 minutes
under TCG, for amd64 alone); arm64 and riscv64 guests were never run
(plan 06: "has not been tried"). The audit's "against" holds: nothing
reaches the business's machines for a long time. **FAIL** on fitness for one
maintainer.

## R9-PC: positive control
AD, K revised and S read the same: the option changes nothing they say.
**PASS.**
