# R2, option 1: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`. Two wordings:
A is the audit's, B is the tightest this trial could write. The application
(`application.md`) uses both and records where they differ.

## Wording A: the audit's
Replaces the rule sentence in `docs/plans/README.md`, "Decisions" (today:
"Rule: when two or more options are viable, choose the most secure, and
record the rationale and the rejected options."):

> Rule: an option is viable only if a person can do their daily work with it
> on the business's own machines, and one maintainer can keep it up. When
> two or more options are viable, choose the most secure, and record the
> rationale and the rejected options.

## Wording B: the tightest (proposed)
Replaces the same sentence:

> Rule: an option is viable only if it keeps the four invariants and is fit
> for the use.
> - **Invariants.** The host runs only the signed release; nothing
>   unverified persists across a reboot; secrets stay out of agents' reach;
>   a failure fails closed. Fitness never admits an option that breaks one.
> - **Fit.** For the machine role it serves, a person can do each task on
>   the daily-work list with it on the business's own machines, and one
>   maintainer can keep it up within the maintenance budget. Both lists are
>   in plan 01.
> - **Evidence.** An option is unfit only when a recorded test on a named
>   machine, or a counted cost against the budget, shows it; an assertion is
>   not evidence. An option not yet tested is treated as fit, the test is
>   named, and it is run before the option reaches a staff machine.
> - **Choice.** When two or more options are viable, choose the most
>   secure. Record the rationale, the rejected options, the evidence, what
>   the choice gives up against the most secure option considered, and the
>   condition that would bring that option back.
> - **Roles.** A machine role that does not serve part of the use says
>   which part, and where it is served meanwhile.
> - **No viable option.** The decision stays open, and nothing that depends
>   on it reaches a staff machine, unless a time-limited exception is
>   recorded under BN with an end date.

Where the invariants come from: K revised and the third audit's section 4.1
(with immutability, the host runs only the release); plan 21 and BS
(nothing added to what may run on a running system); plan 26, control 8, and
R ("Secrets. Never inside the cell"); R and D10 (fail closed).

### The row recording it
> | BY | **The decision rule tests fitness.** An option is viable only if it keeps the four invariants and is fit for the use, shown by test or by counted cost; among viable options the most secure is chosen; what a choice gives up is recorded with the condition that would bring the stricter option back; a decision with no viable option stays open or takes a BN exception with an end date. | AF, BE, BP, BS, D8, AJ, AK, AH, H, AN, X, BM, AC and BF are read again under it (third audit, R2); the founding rules are read under it as well, D8 first. The daily-work list and the maintenance budget are written in plan 01 before any decision is re-read. |

### Plan 01: the two lists (seed, for the maintainer to correct)
**Daily-work list.** From the third audit, sections 3 and 6.5. Each task is
a test, done on a named machine:
1. Read and write mail; browse the web; take a video call in the browser
   with a camera and a wired or USB headset.
2. Write office documents and spreadsheets; read PDF files; keep passwords
   in a password manager.
3. Work on code in one's own environment, with the person's own tools and
   network access; run an agent on a task and review what it produced.
4. Carry a laptop between rooms with the lid closed, and continue the
   session; join Wi-Fi.
5. Copy files to and from a USB disk; back up to an external disk.
6. Install a tool needed for the day's work without stopping other
   people's agents.
7. Receive security fixes without reinstalling.

**Maintenance budget.** Numbers set by the maintainer; until set, the
alpha's measured costs are the reference (one architecture; image build
about 6.5 minutes and boot test 5 to 7 minutes under TCG):
1. Time from an upstream fix's publication to a signed fix on staff
   machines (second audit, finding 33).
2. Architectures and package sets built, signed and tested for each
   release and each erratum.
3. Manual steps and reboots for each release, each erratum and each new
   tool.
4. Lines of code we carry that upstream does not maintain.
