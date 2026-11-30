# 01 Threat model & security policy
**Scope:** THREAT_MODEL.md, defaults policy, decision log.
**Upstream:** OpenBSD "secure by default" philosophy.
**Lessons:** mitigations decay unless owned (see openbsd-lessons: retguard upkeep).
**Decisions (most secure):** default-deny; every new feature needs a threat-model entry and an off-by-default stance if it adds exposure.
**Compat plan:** n/a. **Tests:** doc review gate on PRs touching security-relevant paths.
**Exceptions to the founding rules, D1 to D10 (open; options, recommended first).**
1. **Two levels, both visible.** In the project, an exception is itself an entry in the decision list: which rule, why, what it exposes, and when it is looked at again. On a machine, departing from a default is an approved operation (plan 26), recorded in the audit log and shown whenever the system reports its state, for as long as it lasts. For: no rule is weakened silently, in the project or on a machine; this is compatibility by opt-in, as the threat model says. Against: ceremony for small things.
2. **Project level only; a machine cannot depart from the defaults.** For: every installed system is the same. Against: hardware and uses that need an opt-in become unsupported, which the threat model does not intend.
3. **No process; each exception is argued in review.** For: no overhead. Against: exceptions pile up unseen, which is how defaults decay.
