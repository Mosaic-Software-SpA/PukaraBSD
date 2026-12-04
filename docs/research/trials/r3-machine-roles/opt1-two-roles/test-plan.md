# R3, option 1 (two machine roles): test plan

Trial `pol-r3-two-roles`, branch `trial/pol-r3-two-roles` from `d48e75f`.
A scope option: the trial is an application on paper. Three other agents
are trying desktops on the image at the same time; their results are not
used here (the brief), and section "R3-E" says which of them would confirm
or overturn this option. Written before the draft and the application.

## The option, in the audit's words
Third audit, section 5:

> **R3. Two machine roles.**
> 1. **Tier 1 is the agent host, headless as now. A staff desktop role gets
>    its own plan, which starts when the update path and the person's own
>    cell work (recommended).** For: the first useful machine comes sooner,
>    and the desktop is designed rather than added on. Against: staff keep
>    their present systems for a while.

Section 3, item 1: "No desktop, and no plan for one (G, AS). A video call
can run neither on the host nor in a cell. *Recommended:* tier 1 is the
agent host; staff keep their present desktops until the desktop has a plan
(section 6 sketches one)."

## What it must achieve
1. The exact text the option puts in the decision list (revisions of G and
   AS, and a start condition for the desktop role), as a draft under this
   directory.
2. The list of decisions and plans that would have to change, each with
   what changes.
3. The work items in order, and what blocks what.
4. The risks.
5. Section R3-E: which desktop-trial results would confirm or overturn the
   option's case.

## Environment
The decision list and plans at `d48e75f`, `THREAT_MODEL.md`, the second and
third audits (sections 3, 5, 6 and 7 of the third), the alpha write-up.
Read only. No guest.

## Common test suite for R3 (the same IDs in option 2's plan)
| ID | Test | Pass | Fail |
|---|---|---|---|
| R3-T1 | Decisions and plans that change | Every one is found and its change stated. Completeness is checked against the third audit's own lists (6.7 "Decisions to revise", 7.5, and section 3's items) and against a full read of A to BX and D1 to D10 | A decision the option touches is missing, or a change is stated without its source |
| R3-T2 | Work items in order, and what blocks what | Each item names its blockers; the order has no cycle; the path to the first machine a person uses daily is written out, and nothing on it waits on an item that no plan places | A cycle, or an item blocked by something unplaced |
| R3-T3 | Risks | Each risk names what it endangers (an invariant, daily work, or the maintainer's time) and what would show that it is happening | A risk with no observable sign |
| R3-T4 | Invariants on every machine role the option creates: the host runs only the signed release; nothing unverified persists across a reboot; secrets stay out of agents' reach; failures fail closed | Each role keeps them, or the departure is named and recorded | A role departs silently |
| R3-T5 | Consistency after the change: G, AS, `THREAT_MODEL.md`, plan 16 (graphics), BS, Q and the order of work (AN) read together | No contradiction | A contradiction is left |
| R3-T6 | Fitness: when a person first gets a machine for daily work, and what they use meanwhile; what the maintainer must build, sign and update (images, package sets) | Stated, with the items it depends on | Unstated |
| R3-PC | **Positive control.** Decisions that do not depend on the machine role and must read the same under the option: S (cell label), T (caps), K revised (load-time verification), AB (one workspace file system) | Unchanged | Changed |

## R3-E: evidence from the desktop trials
Not filled by this trial. The section in `results.md` lists, before any
desktop result is known, exactly which results would confirm the option's
case and which would overturn it, so that the orchestrator can fill it in
without reinterpreting the case.

## Pass and fail for the option as a whole
The paper half works if R3-T1 is complete, R3-T2 has no cycle and the path
to a first daily machine depends only on placed items, R3-T4 holds for both
roles, R3-T5 shows no contradiction and R3-PC no change. The verdict between
the options stays conditional on R3-E where the desktop trials can change
it.

## What cannot be tested here, and why
- **A desktop on the image:** other agents are trying it now; their results
  are not available to this trial and are not used. NOT RUN here.
- **The business's laptops:** not available (third audit, item 17).
- **Dates:** no duration is claimed for any work item; the order and the
  blocking are what the trial establishes.
