# 01 Threat model & security policy
**Scope:** THREAT_MODEL.md, defaults policy, decision log.
**Upstream:** OpenBSD "secure by default" philosophy.
**Lessons:** mitigations decay unless owned (see openbsd-lessons: retguard upkeep).
**Decisions (most secure):** default-deny; every new feature needs a threat-model entry and an off-by-default stance if it adds exposure.
**Compat plan:** n/a. **Tests:** doc review gate on PRs touching security-relevant paths.
**Open questions:** formal process for exceptions to D-rules.
