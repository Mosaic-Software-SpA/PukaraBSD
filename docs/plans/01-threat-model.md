# 01 Threat model & security policy
**Scope:** THREAT_MODEL.md, defaults policy, decision log.
**Upstream:** OpenBSD "secure by default" philosophy.
**Lessons:** mitigations decay unless owned (see openbsd-lessons: retguard upkeep).
**Decisions (most secure):** default-deny; every new feature needs a threat-model entry and an off-by-default stance if it adds exposure.
**Compat plan:** n/a. **Tests:** doc review gate on PRs touching security-relevant paths.
**Exceptions to the founding rules, D1 to D10 (decision BN, 2026-12-01: option 1; an operator may switch the approval off for a machine).**
1. **Two levels, both visible.** In the project, an exception is itself an entry in the decision list: which rule, why, what it exposes, and when it is looked at again. On a machine, departing from a default is an approved operation (plan 26), recorded in the audit log and shown whenever the system reports its state, for as long as it lasts. For: no rule is weakened silently, in the project or on a machine; this is compatibility by opt-in, as the threat model says. Against: ceremony for small things. **Chosen.**
2. **Project level only; a machine cannot depart from the defaults.** For: every installed system is the same. Against: hardware and uses that need an opt-in become unsupported, which the threat model does not intend.
3. **No process; each exception is argued in review.** For: no overhead. Against: exceptions pile up unseen, which is how defaults decay.

What the operator may switch off (decision BN, corrected on 2026-12-01). The approval for departing from a default on a machine can be switched off, at setup or in the machine's configuration. The decision was first recorded as offering option 2, a machine that cannot depart from the defaults at all. That was a misreading, and option 2 is not offered. The switch is on unless the operator turns it off. With it off:
- a departure from a default needs no approval;
- the departure is still recorded in the audit log and still shown whenever the system reports its state, and so is the switch itself, for as long as it is off;
- only the operator, outside every cell, can make a departure, as before. The switch removes a check on the operator and gives a cell nothing;
- it covers departures from defaults only. The approval of what an agent asks for (plan 26) is a different mechanism, and this switch does not touch it.

What it gives up: with the approval off, holding root on the host is enough to weaken the machine, and the approval key is no longer needed for it. The question at setup and the manual describe both settings and say this plainly.

How the switch is changed after setup (decision BU, 2026-12-01: option 1). Options considered. At setup the installer asks (decision AP), whichever option is taken.
1. **Switching it off is itself an approved operation, through the approval path in force; switching it on again needs no approval.** Changing the approval path already works this way (plan 26). For: the one act that removes the check needs the approval key, by default a hardware key with its PIN and a touch, which a stolen root shell does not have; it works on a machine nobody can walk up to; tightening is never held up. Against: an operator who has lost the key cannot switch it off except through recovery (decision AA). **Chosen.**
2. **Only from the physical console in single-user mode,** as recovery is in decision AA. For: no path from the network or from a cell. Against: someone has to be at the machine; on a rented machine the console is the provider's web console, guarded by a login at the provider.
3. **A line in a configuration file that root may edit.** For: the simplest, and the plainest reading of "in its configuration". Against: root on the host is then enough to remove the approval, so the approval stops only those who could not have removed it. The record still shows that it was done.
