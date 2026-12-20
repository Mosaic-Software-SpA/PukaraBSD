# R9, option 1: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`. BY is the next
free row letter at `d48e75f`; each trial's draft stands alone. The audit's
four cuts are written out as rows; three words the audit leaves open are
defined here, because the application (`application.md`, R9-T6) found that
each could otherwise be stretched: "promoted", "a TPM driver exists" and
"relinking" (does the pool of decision U count?).

## New row
> | BY | **A scope one maintainer can carry: four cuts, each recorded with what brings it back.** (1) Tier 1 is amd64 only. (2) The sanitizer kernel and syzkaller come before any prototype is promoted, not before it is written. (3) No relinking, neither on the machine nor from a pool of kernels linked in advance, until a TPM driver exists. (4) A machine the business has, with hardware virtualization, is the builder and test host. | arm64 and riscv64 wait; every machine of a release has the same kernel and library layout; the builder is a machine taken from the business, not bought. What ends each cut, and who checks it, is in plan 01, "Cuts". |

## Revised rows
> | BP | **A protection we add is brought to every tier-1 architecture at once. Tier 1 is amd64 (BY).** | No architecture lags inside tier 1. When arm64 returns to tier 1, every protection is brought to it before it counts as done there (plan 06). |

> | AN | **Foundations first:** reproducible rebuild, signing tools, then cells, proxy and broker, then load-time verification, verified boot and the installer. The sanitizer kernel and fuzzing are a gate on promotion, not a step (BY). | "Order of work" below. |

> | U | **Signed relinking:** verify inputs, sign outputs with a TPM key locked after early boot; a release-signed pool where there is no TPM. **Deferred, with the pool, until a TPM driver exists (BY).** | Needs a real TPM driver and bootloader verification (plan 14). Until then the release's own layout runs everywhere, and the alpha's settings stay: `library_aslr=NO`, a kernel relink kit that does nothing, no `/usr/share/relink/usr`. |

> | BA, BW | (text unchanged) **Deferred with U (BY).** | Second audit findings 1, 2, 8, 9 and 11 stay open and come back with U. |

> | X | **The builder and test host is a machine the business has, with hardware virtualization, wiped and used for nothing else (BY).** No release key is used on it. Until it is in place, the QEMU guest. | Dedicated, bought hardware comes when money can be spent (AY). Syzkaller (I), the VM layer (V) and the boot test run on it under hardware virtualization. |

## "Order of work" (decision AN), rewritten
> Foundations first. Each step starts when the one before it works.
> 1. A reproducible rebuild of an unmodified OpenBSD release (N), on the
>    builder (X), signed with throwaway test keys.
> 2. Signing and release tooling (AI), and the written key plan (AA).
> 3. The cell label and its accounting (S, T), then the egress proxy, the
>    broker and the snapshot daemon (P, Q, R, W).
> 4. Load-time verification (K).
> 5. Verified boot (AD, AK), with the loader verifying the kernel.
> 6. The installer (AP).
>
> **Promotion gate.** No prototype is promoted until the sanitizer kernel
> (J), syzkaller and the driver harnesses (I) exist on the test host and the
> prototype has passed them (plan 22). They are built alongside steps 3 to 6,
> and must exist before the first promotion.
>
> **Deferred:** signed relinking (U, BA, BW) until a TPM driver exists. The
> TPM driver is in no step (second audit, finding 34).

## Plan 01, "Cuts" (new section)
> A cut is a part of the plans set aside so that one maintainer can carry
> the rest. Each cut names what it removes, what it accepts, and the
> condition that ends it. A condition is met only by a recorded test on a
> named machine (with its run stamp), and the maintainer records the end of
> a cut as a dated revision of decision BY. A cut does not grow: anything
> more set aside is a new cut, recorded the same way.
>
> **Promoted.** A prototype (code written under the alpha's rule that it is
> never merged as it is) is promoted when it, or code written again from it,
> is merged into `main`, is signed with any key other than a throwaway test
> key, or runs on a machine of the business other than the test host. It is
> promoted only after: syzkaller has descriptions for every system call,
> `ioctl` and `sysctl` it adds or changes; it has run under syzkaller on the
> sanitizer kernel for the time plan 22 sets (proposed: seven days of the
> test host) with every crash in its code fixed and kept as a reproducer;
> plan 22's harnesses cover every parser it adds; and the other promotion
> conditions on record (the third audit's R11, decision AZ) are met.
>
> | Cut | Removes | Accepts | Ends when |
> |---|---|---|---|
> | 1. amd64 only | arm64 and riscv64 in tier 1; their builders and test guests; every protection ported three times; finding 35 (riscv64 fails plan 17's gate) and the V and J exceptions of finding 36 | arm64 and riscv64 machines get no tier-1 protection; an amd64 assumption inside a protection is found only when an architecture returns | for arm64: the business has an arm64 machine it wants in tier 1, a builder and a test guest for arm64 run every gate, and its TPM path exists or is recorded as an exception to D9; for riscv64: in addition, plan 17's gate passes (retguard, an IOMMU driver) |
> | 2. Sanitizer at promotion | AN's step 3 as a precondition of writing anything after it | sanitizer findings arrive after more code is built on the bug; prototypes are written without it, as the alpha's were | not a cut of work; it ends if a promoted prototype is found to have skipped the gate, and then step 3 returns before writing |
> | 3. No relinking | U, BA and BW (the relinker of finding 1, the machine-signed record, the TPM key's use); the pool; the twelve relinked executables of finding 9 | the kernel, `ld.so`, `libc`, `libcrypto` and the twelve executables have the release's layout on every machine: one leaked address gives an attacker every other address inside that object, and a kernel exploit built against the release's `/bsd` needs no per-machine offsets | a TPM 2.0 driver that, on a named machine of the business, creates a key, signs with it and refuses to sign once early boot has ended, shown by the boot test; and the loader verifies the kernel (R11). The pool may return earlier, as its own dated revision, once the loader verifies the kernel |
> | 4. A machine the business has as builder | the dedicated, bought hardware of X before the first signed release | the builder shares a history with the machine's former use; one fewer machine for daily work | AY allows the purchase |
