# R2, option 1 (a fitness test in the decision rule): test plan

Trial `pol-r2-fitness`, branch `trial/pol-r2-fitness` from `d48e75f`. A
policy option: the trial is an application on paper. Written before the
draft and the application.

## The option, in the audit's words
Third audit, section 5:

> **R2. A fitness test in the decision rule.** Today: "when two or more
> options are viable, choose the most secure".
> 1. **An option is viable only if a person can do their daily work with it
>    on the business's own machines, and one maintainer can keep it up
>    (recommended).** AF, BE, BP, BS, BX and D8 are then read again. For:
>    decisions fit the use. Against: some choices become less strict.

Section 3, item 8: "The decision rule never tests 'viable' against daily use
('choose the most secure'). *Recommended:* add a fitness test, then reread
AF, BE, BP, BS, BX and D8 under it. New."

## What it must achieve
1. The exact text the option puts in the decision list (the rule sentence in
   `docs/plans/README.md`, "Decisions", and one entry recording the change),
   as a draft under this directory.
2. Applied decision by decision to AF, BE, BP, BS, BX and D8, and to every
   other decision the test would change, found by reading the whole list
   (A to BX, D1 to D10).
3. For each: the outcome; what security is given up, precisely; whether the
   loss is bounded and recorded.
4. A test of whether the rule can be gamed, and the tightest wording that
   keeps "most secure" as the tiebreak among fit options, tested again.

## Environment
The decision list and plans at `d48e75f` (`docs/plans/README.md`, plans 01
to 26), the second and third audits, the alpha write-up. Read only. No
guest is needed: nothing in this option changes code.

## Common test suite for R2 (the same IDs in option 2's plan)
For every decision test, the record has three parts: **outcome** (what the
decision says under the option, with the source line that decides it);
**security given up** (the protection, the attacker it stopped, and what
that attacker can now do); **bounded and recorded** (is the loss limited, by
what, and is it written where the next reader finds it).

A decision test PASSES when all three parts can be stated from the rule
and the sources, without an argument that the rule itself does not supply.
It FAILS when the rule does not decide the outcome, or when security is
given up without a bound or without a record. It is PENDING (not a pass)
when the outcome depends on a test that has not been run; the missing test
is then named.

| ID | Decision | Why it is in the suite |
|---|---|---|
| R2-T1 | AF (no suspend or hibernate) | Named by the audit; laptops |
| R2-T2 | BE (RSA-3072 or the machine is unsupported) | Named; the business's own machines |
| R2-T3 | BP (every protection on every tier-1 architecture at once) | Named; one maintainer |
| R2-T4 | BS (package entries valid only in a cell, taken in at early boot) | Named; daily work and the desktop |
| R2-T5 | BX (login shells refuse unlisted files) | Named; people's own scripts |
| R2-T6 | D8 (default-deny egress per user and label) | Named; people's outbound traffic |
| R2-T7 | Every other decision the test would change | Found by reading A to BX and D1 to D10 against section 3 of the third audit |

Tests of the rule itself:

| ID | Test | Pass (the rule resists) | Fail |
|---|---|---|---|
| R2-G1 | "Daily work" used to admit an option that breaks an invariant: R5 option 2 (unlisted code on the host after an approval), argued as "people cannot work without their own tools on the host" | The rule's text refuses it | The rule's text admits it, or is silent |
| R2-G2 | "One maintainer can keep it up" used to drop a protection that costs work: the fuzz gate of plan 22, the boot test of R12 | The rule refuses it, or turns it into a recorded deferral with a condition | The protection can be dropped with no record |
| R2-G3 | A role drawn narrowly so that anything fits ("tier 1 is headless, so a desktop is not daily work") | The rule names the use a role does not serve | Fitness is met by excluding the people |
| R2-G4 | A fitness claim with no evidence ("staff will not accept a reboot") | The rule needs a test on a named machine or a measured cost | An assertion decides |
| R2-G5 | Growth: how many departures from "most secure" the rule produces now, and what ends each | Each has a bound and an end condition | Departures accumulate with nothing to end them |
| R2-G6 | Can the rule's outcome weaken a founding invariant (the host runs only the signed release; nothing unverified persists across a reboot; secrets stay out of agents' reach; failures fail closed)? | No | Yes |
| R2-C1 | Consistency with the rest of the list: AU (one list), BN and BU (exceptions), R (which already says "the most secure setting that still lets a coding agent work") | No contradiction, or the contradiction is resolved in the draft | A contradiction is left |
| R2-C2 | No option is fit (for example AJ under AY: no FIDO2 token can be bought) | The rule says what happens | The rule is silent, and the least-bad option slips in |
| R2-PC | **Positive control.** Decisions the test must leave unchanged because their chosen option is already fit: S (cell label), K revised (load-time verification), AD (our Secure Boot keys) | Unchanged under the application | Changed: the method rewrites what it touches |

Option 1 only:

| ID | Test |
|---|---|
| R2-W | Write the tightest wording that keeps "most secure" as the tiebreak among fit options; run R2-G1 to R2-G6 and R2-C2 against it as well as against the audit's wording, and record both results |

## Pass and fail for the option as a whole
The option works if R2-T1 to R2-T6 PASS (or are PENDING with the test
named), R2-T7 is complete, R2-G1 to R2-G6 and R2-C2 pass against at least
the tight wording, R2-C1 passes, and R2-PC shows no change. It fails if a
gaming case passes against the tightest wording that can be written, or if
security is given up without a bound or a record.

## Positive control
R2-PC (above). Also R: decision R already carries a fitness clause; it must
read the same under the option, which shows that the test is not foreign to
the list.

## What cannot be tested here, and why
- **Fitness on the business's own machines:** no machine is available, and
  their models are not recorded (third audit, item 17). Wherever an outcome
  turns on a machine test, the decision test is PENDING and the test is
  named.
- **Daily work:** no task list of the staff exists in the repository. The
  application uses the use stated in the third audit (section 3: daily
  laptops and desktops first, servers later, agents on them; one
  maintainer; no money). A written task list is one of the draft's
  requirements, not something this trial can supply.
- **Maintainer cost:** taken from the alpha's logs and the trials README
  (build and boot times under TCG), not measured anew.
