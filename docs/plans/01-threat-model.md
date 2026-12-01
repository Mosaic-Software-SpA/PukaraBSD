# 01 Threat model & security policy
**Scope:** THREAT_MODEL.md, defaults policy, decision log.
**Upstream:** OpenBSD "secure by default" philosophy.
**Lessons:** mitigations decay unless owned (see openbsd-lessons: retguard upkeep).
**Decisions (most secure):** default-deny; every new feature needs a threat-model entry and an off-by-default stance if it adds exposure.
**Compat plan:** n/a. **Tests:** doc review gate on PRs touching security-relevant paths.
**Exceptions to the founding rules, D1 to D10 (decision BN, 2026-12-01: option 1; an operator may choose option 2 for a machine).**
1. **Two levels, both visible.** In the project, an exception is itself an entry in the decision list: which rule, why, what it exposes, and when it is looked at again. On a machine, departing from a default is an approved operation (plan 26), recorded in the audit log and shown whenever the system reports its state, for as long as it lasts. For: no rule is weakened silently, in the project or on a machine; this is compatibility by opt-in, as the threat model says. Against: ceremony for small things. **Chosen.**
2. **Project level only; a machine cannot depart from the defaults.** For: every installed system is the same. Against: hardware and uses that need an opt-in become unsupported, which the threat model does not intend. **Offered: an operator may set a machine this way, at setup or in its configuration.**
3. **No process; each exception is argued in review.** For: no overhead. Against: exceptions pile up unseen, which is how defaults decay.

As written, option 2 is the stricter setting: a machine set this way cannot depart from the defaults at all, and so needs no approvals for departures. It was asked for as a way to weaken option 1, so if something else was meant, such as dropping the approval or the record on a machine, that is a different setting and is not decided here. A setting that can be left as easily as it is entered adds nothing, so how a machine leaves it matters (open; options, recommended first):
1. **Only from the physical console in single-user mode,** as recovery is in decision AA. For: neither an agent nor someone on the network can undo it. Against: someone has to be at the machine.
2. **By an approved operation.** For: can be done remotely. Against: the setting is then option 1 with one more approval.
3. **Only by installing again.** For: the strongest. Against: costly for a mistake at setup.
