# R9, option 1: the application

The draft (`draft.md`) applied to the decision list and plans at `d48e75f`
(plans 01, 06, 14, 17, 22, 23; the "Order of work"), the second audit
(findings by number) and the third audit (sections 3, 4.2, 5 and R9 to R11).
The relinking measurement (R9-M, R9-K) is reported in `results.md`; this file
uses its outcome where a decision depends on it.

## R9-T1: architectures

| Decision or text | Under option 1 | Change |
|---|---|---|
| BP | Keeps its sentence; tier 1 is amd64 | Row text gains "Tier 1 is amd64"; consequence column rewritten (draft) |
| Plan 17 | Tier-1 list: amd64. arm64 and riscv64 tier 2, with the return conditions of plan 01, "Cuts" | Rewritten scope line |
| Plan 06 | "Builders and test guests of their own from the start" for arm64 and riscv64: removed until return | Section rewritten |
| J (KASAN amd64 first) | Already amd64; the contradiction with BP (finding 36) disappears | None |
| V (VM layer on amd64) | Already amd64; no longer an unrecorded exception to BP (finding 36) | None |
| AC (amd64 IOMMU gate) | Unchanged; still not placed in the order of work (finding 34) | None; stays open by name |
| D9 | No arm64 TPM exception needed while arm64 is tier 2 (finding 35, option 1) | None |
| Findings 35, 36 | Resolved by the cut: riscv64 leaves tier 1; BP covers one architecture | Closed by BY |

Security given up: none on a machine today, since no tier-1 protection runs
on arm64 or riscv64 (the alpha built amd64 only). What waits is a future
arm64 machine of the business. Unknown: whether the business has arm64
machines (third audit, item 17); if it does, the cut leaves them on their
present systems. **PASS.**

## R9-T2: sanitizer kernel and fuzzing

| Decision or text | Under option 1 | Change |
|---|---|---|
| AN, step 3 | Leaves the sequence; becomes the promotion gate | Order rewritten (draft) |
| J, I | Unchanged in content; their deadline becomes "before the first promotion" | Consequence text |
| BO (kCFI measured on the debug kernel) | Follows J: before the first promotion | None |
| F ("our own automated bug-finding once base is stable") | Consistent: fuzzing is tied to promotion | None |
| Plan 22 | Gains the promotion definition's test (descriptions, a time on the sanitizer kernel, crashes fixed and kept) | New paragraph |
| The alpha's departure | The alpha wrote prototypes of steps 4 to 6 without step 3 (alpha pass, answer 3) | Ratified, with the gate after it |
| R11 (third audit) | Also "before any prototype is promoted"; the draft's definition of "promoted" serves both | Shared definition |

Finding: this cut moves work, it removes none. J, I and the harnesses must
still exist before the first promoted prototype, and every useful machine
runs promoted code (the cell label, load-time verification). So the cut does
not shorten the path to a first useful machine; it lets the prototypes and
the sanitizer port be written in either order, and the alpha showed what
writing prototypes first finds (third audit, section 1). The audit's "For:
the work fits one person" holds for cuts 1, 3 and 4, not for this one.

It also depends on cut 4: syzkaller under TCG on this host is impractical
(the alpha's boot test alone takes 5 to 7 minutes; QEMU's threaded TCG
aborted five times, third audit 4.2). Without a host with hardware
virtualization, the gate cannot be run in a useful time, and the cut becomes
a deferral without end. **PASS** with the dependency recorded.

## R9-T3: relinking

| Decision or text | Under option 1 | Change |
|---|---|---|
| U, BA, BW | Deferred until a TPM driver exists, the pool included | Rows marked deferred (draft) |
| Plan 14 ("Why this is hard", the pool) | The pool is named as deferred, and as the first thing that may return (once the loader verifies the kernel) | Paragraph |
| Findings 1, 2, 8, 11 | Dormant: there is no signing stage to attack; open by name, back with U | None |
| Finding 9 | Option 2 in effect meanwhile: the twelve executables ship linked by the release | Recorded |
| AF, BG | Already say "once the driver exists"; unchanged | None |
| Plan 21 (the machine-signed record) | Holds no relinked files while the cut lasts | None |
| Order of work, step 5 | U leaves step 5; finding 34's "U needs a TPM driver that is in no step" is answered by naming it as unplaced | Rewritten |

What the measurement adds (details and evidence in `results.md`): turning
library relinking back on in today's image is not a smaller protection, it is
a machine that does not work. The relink runs at securelevel 0 before the
list is loaded, replaces the listed files with relinked ones, and from the
moment enforce mode is on every dynamically linked program is killed. So the
cut does not take away something the alpha could ship; it records that
relinking cannot come back until the relinked outputs are vouched for (U and
BW), which needs the TPM key or the pool. The same holds under option 2, so
the options differ only in whether U's work is on the path to the first
machine.

Security given up, precisely: OpenBSD's per-boot random link order of the
kernel (`reorder_kernel`), of `ld.so`, `libc` and `libcrypto`
(`reorder_libs`), and of the twelve executables. Address-space layout
randomization of where each object is mapped stays. An attacker who learns
one address inside one of these objects knows every other address in it on
every machine of the release, and a kernel exploit needs no per-machine
offsets. Bounded: to the release's own layout, published with the release;
recorded in BY and U; ended by a test (draft). **PASS.**

## R9-T4: builder and test host

| Decision or text | Under option 1 | Change |
|---|---|---|
| X | A machine the business has, wiped, used for nothing else, no release key | Rewritten (draft) |
| AY | Consistent: nothing is bought. AY's note that the dedicated build machine is "not due before the first signed release" is answered: the business's machine serves | None |
| AN, step 1 | "On the builder (X)" now means the business's machine; signed with throwaway test keys (finding 34's correction, taken here because cut 4 names the builder) | Rewritten |
| Plan 23 (dedicated-hardware rule) | Becomes "a machine taken for this role only"; bought hardware when AY allows | Paragraph |
| V, I | Testable for the first time: the VM layer needs `vmm(4)` on amd64 bare metal; syzkaller needs fast guests | None to the rows; their tests become possible |
| Findings 34, 41 | "Where CI runs" gets an answer; the extra builders of finding 34 are not needed (cut 1) | Partly resolved |
| Third audit, item 14 | Answered | — |

Security given up: the builder's integrity rests on a machine with a past
(firmware, previous owners and uses); a bought, dedicated machine has a
shorter history. Bounded by wiping it, using it for nothing else, keeping
release keys off it (X already says so) and by the reproducible build (A2:
two trees under two host names gave identical objects), which lets a second
build elsewhere check what it produced. Unknown: whether the business has a
spare machine with hardware virtualization (item 17). If it has none, the
cut cannot be carried out, and cut 2's gate has no host. **PASS** (PENDING
the inventory).

## R9-T5: consistency
After the draft: BP and J agree (amd64 first is all of tier 1); V is no
longer an exception; X and AY agree; AN no longer places U in a step before
the TPM driver it needs. Still open by name, as before: AC is in no step
(finding 34), the package toolchains are not placed before step 3 (finding
34), the TPM driver is in no step. Not contradicted by anything remaining:
plan 14's pool is named as deferred rather than silently dropped. A note for
the maintainer: the third audit states the sanitizer cut two ways, "the
sanitizer after cells" (section 3, item 9) and "before any prototype is
promoted" (R9); the draft uses R9's, which is the narrower. **PASS.**

## R9-T6: gaming and creep

| Question | Under the audit's wording | Under the draft |
|---|---|---|
| Is "promoted" defined? | No: nowhere in the plans (searched) | Defined by three events (merge, non-test key, a business machine other than the test host) and a gate |
| Can a prototype reach staff without the gate? | Yes: "it is only a trial on one machine" | No: any business machine other than the test host is promotion |
| Who decides "a TPM driver exists"? | Unstated | A recorded test on a named machine: key made, signing works, signing refused after early boot |
| Does "no relinking" cover the pool? | Ambiguous: U gives the pool to machines without a TPM, which is every machine while no driver exists | Yes, named; the pool can return earlier only as its own revision |
| Who decides that the business needs arm64? | Unstated | The inventory, plus a builder and guest that run every gate |
| Can the cuts grow ("one maintainer cannot carry X either")? | Nothing stops it | A cut does not grow; more is a new cut, recorded with its own end condition |
| Can cut 4 become "the builder is also someone's laptop"? | Yes | No: wiped, used for nothing else |

The audit's wording answers none of the seven questions; the draft answers
all of them. **PASS** (for the draft).

## R9-T7: fitness
Work items before a first staff machine that the option removes: arm64 and
riscv64 builders and guests, each protection ported twice more (cut 1); the
relinker program, the machine-signed record, the TPM key's use, the pool and
the twelve executables (cut 3); buying a build machine (cut 4, which AY
forbids anyway). Items it keeps: the gate (R1), R11, J and I before the first
promotion, the agent services joined, agents, R10's keys; and, for staff
desktops, R4 and R5 (R3's application). Measured on this host (from the
alpha's logs and this trial): image build about 6.5 minutes and boot test 5 to
7 minutes under TCG; one guest boot in this trial failed when the boot loader
received a garbled command under host load (`results.md`, deviations). Each
of those numbers improves with hardware virtualization, which is cut 4.

## R9-PC: positive control
AD (our Secure Boot keys), K revised (load-time verification) and S (the
cell label) read the same after the draft. None names an architecture other
than amd64 in practice, none depends on relinking, and the builder change
does not touch them. **PASS.**
