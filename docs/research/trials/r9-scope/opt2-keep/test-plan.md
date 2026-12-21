# R9, option 2 (keep the scope): test plan

Trial `pol-r9-keep`, branch `trial/pol-r9-keep` from `d48e75f`. Written
before the draft and the application.

## The option, in the audit's words
Third audit, section 5, R9 "A scope one maintainer can carry (BP, AN, U)":

> 2. **Keep the scope.** Against: nothing reaches the business's machines
>    for a long time.

Keeping the scope means the decisions stand as written: BP (every
protection we add on every tier-1 architecture at once; plan 17 names
amd64, arm64 and riscv64), AN (the sanitizer kernel, syzkaller and the
driver harnesses as step 3, before cells), U, BA and BW (signed relinking
in tier 1, with a release-signed pool of kernels where there is no TPM),
and X (an OpenBSD guest under QEMU as the first builder; dedicated hardware
before the first signed release).

## What it must achieve
1. The exact text the option puts in the decision list. Keeping the scope
   adds no new rule, but the open findings that the scope leaves (second
   audit 34, 35 and 36) need an entry either way; the draft says what
   keeping the scope writes for each.
2. Applied decision by decision: what keeping each item requires, in work
   and in prerequisites, and what it protects.
3. What risk keeping accepts, and what would make keeping the right choice.

## Environment
The decision list and plans at `d48e75f`, the second and third audits, the
alpha write-up, the alpha's logs for measured costs. Read only. No guest of
its own: the relinking measurement is run once, on `pol-r9-cut`'s image
(`docs/research/trials/r9-scope/opt1-cut/test-plan.md`, R9-M and R9-K, on
branch `trial/pol-r9-cut`), and is cited here as evidence for what keeping
signed relinking in tier 1 requires before relinking can be turned on. It
is a measurement of the alpha image, not of either option's changes.

## Common test suite for R9 (the same IDs as in option 1's plan)
Each test rereads the named decisions under the option and records the
outcome. A test PASSES when the outcome is stated with its source lines, the
outcome is consistent with the rest of the list, and any protection given
up (or work required) is named with its bound and its record. It FAILS when
a protection is lost without a record, a contradiction is left or created,
or a "comes back when" condition cannot be observed by anyone.

| ID | Item | Decisions and plans reread |
|---|---|---|
| R9-T1 | Architectures | BP; plan 17 (scope, gate); plan 06 (order of adoption); J; V; AC; D9; second audit findings 35, 36 |
| R9-T2 | Sanitizer kernel and fuzzing | AN (step 3); J; I; BO; F; plan 22; the alpha's recorded departure; R11 and R12 of the third audit |
| R9-T3 | Relinking | U; BA; BW; plan 14 ("Why this is hard", the pool); second audit findings 1, 2, 8, 9, 11; AF and BG where they lean on the TPM driver; plan 21's machine-signed record |
| R9-T4 | Builder and test host | X; AY; AN step 1; plan 23's dedicated-hardware rule; V and I (they need guests); second audit findings 34 and 41 ("where CI runs") |
| R9-T5 | Consistency | Under the option: do two active decisions contradict, does a plan cite an obligation nothing places, are findings 34 to 36 resolved or left open by name? |
| R9-T6 | Gaming and creep | Does keeping the scope hide a cut that happens anyway in practice (a decision kept on paper while the work goes elsewhere)? |
| R9-T7 | Fitness | Work items that must exist before a first staff machine, counted under the option; measured costs on this host (boot, image build, builder) from the alpha's logs |
| R9-PC | Positive control (paper) | A decision the option must leave unchanged (AD, K revised, S): the application must not alter it |

## Positive control
R9-PC. For the cited measurement, its own positive control is R9-M0 in
`pol-r9-cut` (the unchanged image boots and enforces).

## What cannot be tested here, and why
- **arm64 and riscv64 builders, KASAN and syzkaller on OpenBSD, a TPM
  driver, the pool of kernels:** none exists; the work each needs is
  counted from the plans, not measured. NOT RUN.
- **Hardware virtualization:** none on this host (trials README). BLOCKED.
- **The business's own machines:** not available; whether any is arm64 is
  unknown (third audit, item 17).
