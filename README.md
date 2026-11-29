# nouveauBSD

A security-first BSD. **Foundation:** OpenBSD (security model, hardening culture, minimal base).
**Hardware breadth:** NetBSD (autoconf, bus_space/bus_dma, rump, 50+ architectures).
**Rule:** when options conflict, choose the most secure one, and log it in [DECISIONS.md](DECISIONS.md).
**Extra assumption:** AI agents may be malicious and can operate the machine like an end user ([plan](docs/plans/26-ai-agent-safeguards.md)).

Status: planning only. No upstream source imported yet.

## Map
- [THREAT_MODEL.md](THREAT_MODEL.md), [SECURITY.md](SECURITY.md), [DECISIONS.md](DECISIONS.md)
- [suggestions.md](suggestions.md) - concrete proposals; [ideas.md](ideas.md) - speculative/long-term
- [docs/research/](docs/research/) - what OpenBSD/NetBSD had to fix, with commit references
- [docs/plans/](docs/plans/) - one plan per OS component (index: [docs/plans/README.md](docs/plans/README.md))

## Licensing
OpenBSD/NetBSD code is BSD/ISC-style. Preserve all notices. No GPL/CDDL code in the base (see [docs/plans/licensing.md](docs/plans/licensing.md)).
