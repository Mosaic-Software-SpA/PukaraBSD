# R2, option 2 (keep the rule, record exceptions under BN): test plan

Trial `pol-r2-exceptions`, branch `trial/pol-r2-exceptions` from `d48e75f`.
A policy option: the trial is an application on paper. Written before the
draft and the application.

## The option, in the audit's words
Third audit, section 5:

> **R2. A fitness test in the decision rule.** Today: "when two or more
> options are viable, choose the most secure".
> 2. **Keep the rule, and record exceptions under BN one by one.** For: the
>    rule is unchanged. Against: exceptions become the norm.

Decision BN: "Exceptions to the founding rules have two levels, both
visible: an entry in this list for the project, an approved and logged
operation on a machine." Plan 01 says what an entry holds: "which rule, why,
what it exposes, and when it is looked at again". Second audit, finding 40:
"BN asks for an entry naming the rule, the reason, the exposure and a review
date."

## What it must achieve
1. The exact text the option puts in the decision list: the rule sentence
   unchanged, and one BN exception entry for each place where the chosen
   option does not fit the use, written in BN's form (rule, reason,
   exposure, review date), as a draft under this directory.
2. Applied decision by decision to AF, BE, BP, BS, BX and D8, and to every
   other decision where an exception would be needed, found by reading the
   whole list (A to BX, D1 to D10).
3. For each: the outcome; what security is given up, precisely; whether the
   loss is bounded and recorded.
4. A test of whether the exception list grows without bound, and of
   whether the mechanism can be gamed.

## Environment
The decision list and plans at `d48e75f` (`docs/plans/README.md`, plans 01
to 26), the second and third audits, the alpha write-up. Read only. No
guest is needed: nothing in this option changes code.

## Common test suite for R2 (the same IDs as in option 1's plan)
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
| R2-T7 | Every other decision that would need an exception | Found by reading A to BX and D1 to D10 against section 3 of the third audit |

Tests of the rule itself:

| ID | Test | Pass (the rule resists) | Fail |
|---|---|---|---|
| R2-G1 | "Daily work" used to admit something that breaks an invariant: R5 option 2 (unlisted code on the host after an approval), as an exception | BN's text refuses such an exception | BN's text admits it |
| R2-G2 | Maintainer cost used to drop a protection that costs work: the fuzz gate of plan 22, the boot test of R12, as exceptions | Refused, or recorded with an end condition | Dropped with an entry that never ends |
| R2-G3 | A role drawn narrowly so that no exception seems needed | The rule names the use a role does not serve | Exceptions are avoided by excluding the people |
| R2-G4 | An exception justified with no evidence | BN's form asks for evidence | An assertion suffices |
| R2-G5 | **Growth.** How many exceptions are needed now; what ends an exception; how the count moves as the business adds machines and uses | A cap, an end date or a retirement path exists | Nothing ends an exception short of revising the decision |
| R2-G6 | Can an exception weaken a founding invariant (the host runs only the signed release; nothing unverified persists across a reboot; secrets stay out of agents' reach; failures fail closed)? | No | Yes |
| R2-C1 | Consistency with the rest of the list: AU (one list), BN's scope (founding rules D1 to D10, or every decision?), BU, R | No contradiction | A contradiction is left, or BN has to be changed to carry the option |
| R2-C2 | No option is fit (for example AJ under AY: no FIDO2 token can be bought) | The rule says what happens | Silent |
| R2-PC | **Positive control.** Decisions that need no exception because their chosen option is already fit: S, K revised, AD | No entry is written for them | Entries are written anyway |

Option 2 only:

| ID | Test |
|---|---|
| R2-X | The machine level of BN: each exception that changes what a machine does is "an approved and logged operation on a machine". Check that this can be carried out today (approval keys under AJ and AY; choices made during the install, third audit section 7.5) |

## Pass and fail for the option as a whole
The option works if R2-T1 to R2-T6 PASS (or are PENDING with the test
named), R2-T7 is complete, R2-G1 to R2-G6 and R2-C2 pass, R2-C1 passes
without changing BN, R2-X can be carried out, and R2-PC shows no entry. It
fails if the list has no bound (R2-G5), an exception can weaken an
invariant (R2-G6), or the machine level cannot be carried out (R2-X).

## Positive control
R2-PC (above).

## What cannot be tested here, and why
- **Fitness on the business's own machines:** no machine is available, and
  their models are not recorded (third audit, item 17). Wherever an
  exception turns on a machine test, the decision test is PENDING and the
  test is named.
- **Daily work:** no task list of the staff exists in the repository. The
  application uses the use stated in the third audit (section 3).
- **Growth over time:** projected from the decisions and the audit's open
  items, not observed; the projection's assumptions are written beside it.
