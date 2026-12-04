# R9, a scope one maintainer can carry: comparison

Both options were tried on paper on the same tests (R9-T1 to T7, R9-PC),
against the decision list at `d48e75f`. The brief's one measurement
(relinking turned back on in a trial image, booted under enforce at
securelevel 2) was run on option 1's branch; it measures today's image,
which is the same under both options.

| Option | Branch | Draft and application | Results |
|---|---|---|---|
| 1. Cut: amd64 only; sanitizer before promotion; no relinking until a TPM driver; a business machine as builder | `trial/pol-r9-cut` | 4e93235 (scripts 72594bd, 74c22c9) | `docs/research/trials/r9-scope/opt1-cut/results.md` |
| 2. Keep the scope | `trial/pol-r9-keep` | 9a71f5c | 7a844af (`.../opt2-keep/results.md`) |

## Verdict
**Option 1, in the draft's wording**, which defines what the audit's wording
leaves open ("promoted", "a TPM driver exists", whether the pool counts as
relinking) and records each cut with the test that ends it. Option 2 gives up
nothing in the design but cannot be carried out as written: it contradicts
itself in four places, the step everything waits for has no host on which it
can run usefully, and its builder rule blocks the first signed release while
AY stands.

## The measurement
Library relinking switched back on (only the alpha's `library_aslr=NO` line
removed and the release's relink kits restored, run 20261203T053306Z), then
a normal boot (run 20261203T054005Z):
- The relink ran at securelevel 0, before the list was loaded, and
  completed for all fifteen targets; only the copy of the old `ld.so` to
  `ld.so.save` was refused (EPERM). The relink does not fail on immutable
  files.
- Enforce mode came on as usual (798 hashes, 0 refusals at that moment);
  from then on every dynamically linked program was killed ("Abort trap"):
  the rest of `rc`, the network and local daemons, `reorder_kernel`. No login
  prompt appeared in 2400 seconds. The boot breaks.
- Refusal reasons and the state of each target: option 1's `results.md`
  (single-user collection, R9-M3).
- The kernel half (R9-K1 to K3: does `reorder_kernel` replace `/bsd` at
  securelevel 2?) was NOT RUN; the kit is built and the scripts are
  committed.

What it decides: relinking cannot come back in today's image without
breaking the machine, under either option, until the relinked outputs are
vouched for (U and BW). So option 1's relinking cut takes away nothing the
alpha could ship, and option 2 buys no relinking sooner; the options differ
only in whether U's work (a TPM driver, the relinker, the machine-signed
record, the pool) is on the path to the first machine.

## By the rubric
| | Option 1 (draft) | Option 2 |
|---|---|---|
| Security (what protection is given up) | arm64 and riscv64 tier-1 protection (none runs today); per-boot relinking of the kernel, `ld.so`, `libc`, `libcrypto` and twelve programs (already off; measured that it cannot be on without U and BW); a bought, dedicated builder (bounded: wiped, used for nothing else, no release key, reproducible build). No invariant weakened | Nothing in the design; two exceptions remain even when carried in full (V on arm64, D9 on arm64 and riscv64) |
| Soundness: consistency | Removes findings 35 and 36 and finding 34's U problem; AC, the package toolchains and the TPM driver stay open by name | Four contradictions as written; the costly way out of three leaves AY unresolved |
| Soundness: gaming | The draft answers all seven gaming questions; the audit's wording answers none | Departed from twice already without a full record (V; the alpha's prototypes before step 3) |
| Fitness | Removes the most work; the sanitizer cut moves work but removes none and needs cut 4's host; cut 4 is PENDING an inventory (does the business have a spare machine with hardware virtualization?) | The step everything waits for has no host; the first signed release waits for a purchase |

## What the evidence here cannot decide
- Whether the business has an arm64 machine it wants in tier 1, or a spare
  amd64 machine with hardware virtualization (third audit, item 17).
- How fast syzkaller runs under TCG (not measured), which decides whether
  option 2's step 3 or option 1's promotion gate can run on this host.
- Whether `reorder_kernel` replaces `/bsd` under enforce at securelevel 2
  (R9-K, not run): the sources say it would, since it runs after the
  securelevel is raised and `/bsd` is neither listed nor flagged.
