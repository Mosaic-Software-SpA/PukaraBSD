# R9, option 2: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`. BY is the next
free row letter at `d48e75f`; each trial's draft stands alone.

Keeping the scope changes no row: BP, AN, U, BA, BW and X stay as written.
But three open findings of the second audit say the scope as written
contradicts itself (findings 34, 35 and 36), and each offers a cheap way out
that is a cut (riscv64 to tier 2; debug tooling on amd64 first). Keeping the
scope therefore means taking the costly way out of each, and the draft
writes those out, so that the option is tested as something that can be
carried out.

## New row
> | BY | **The scope stays as planned:** tier 1 is amd64, arm64 and riscv64 (plan 17), each protection on all three at once (BP); the sanitizer kernel and fuzzing before anything after them is written (AN); signed relinking with a TPM key, and a release-signed pool where there is no TPM (U, BA, BW); dedicated hardware for the builder before the first signed release (X). | Nothing reaches the business's machines for a long time (third audit, R9). Carried out without contradiction only with the rows below. |

## Rows the option needs to be consistent
> | J (revised) | **Port KASAN to every tier-1 architecture at once, debug kernels only** (second audit, finding 36, option 2). | The largest port in the plan, three times, before the first fuzzing run. |

> | BP, exception | **V's VM layer exists on amd64 only;** on arm64 the cell is the boundary and the level is reported (V). Recorded as an exception to BP, looked at again each release. | OpenBSD's `vmm(4)` runs on amd64 only (`vmm0 at mainbus0` in amd64's `GENERIC`, line 38; nothing in arm64's or riscv64's); the lack on arm64 is software, which BP's exemption for missing hardware does not cover (finding 36). |

> | Plan 17's gate on riscv64 | **riscv64 stays tier 1: retguard is written for the riscv64 back end of the base compiler, and an IOMMU driver for riscv64** (finding 35, option 2, extended to the gate's second condition). | Compiler back-end work and a driver, neither upstream, before anything else is built. |

> | D9, exception | **arm64 and riscv64 have no TPM driver** (`tpm` attaches only in amd64's `GENERIC`): they use U's pool, and measured boot is absent there until a driver exists. Recorded as an exception to D9. | Finding 35. |

> | AN (corrected) | Step 1 uses throwaway test keys and says so; U moves into the verified-boot step, after the loader verifies the kernel, with a TPM driver named there as work; the package toolchains are placed before step 4; the arm64 and riscv64 builders and test guests, and AC, are placed in step 1 (finding 34, option 1). | Step 5 no longer depends on step 6 or on unplaced work. |

> | X with AY | **The first signed release waits until a dedicated build machine can be bought.** | AY's own note: the dedicated build machine is "not due before the first signed release", so it is due then. |

## Not changed
The alpha's prototypes were written before step 3 (alpha pass, answer 3).
Under this option they stay prototypes that are never merged as they are
(alpha pass, answer 4), and the code written again from them waits for
step 3. No row is needed for that; the order of work already implies it.
