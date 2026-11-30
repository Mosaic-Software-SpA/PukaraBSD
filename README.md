# PukaraBSD

*A pukara is a hilltop fortress of the Andes. The project was called nouveauBSD until 2026-11-30.*

A security-first BSD. **Foundation:** OpenBSD (security model, hardening culture, minimal base).
**NetBSD's role:** reference and a source of selected pieces ported deliberately, not a second base (see [project-level decisions](docs/plans/README.md)).
**Rule:** when options conflict, choose the most secure one, and log it in the [decision list](docs/plans/README.md), which is the only one.
**Extra assumption:** AI agents may be malicious and can operate the machine like an end user ([plan](docs/plans/26-ai-agent-safeguards.md)).

Status: planning only. No upstream source imported yet; `openbsd-src/` and `netbsd-src/` are untracked local reference clones.

## Map
- [THREAT_MODEL.md](THREAT_MODEL.md), [SECURITY.md](SECURITY.md), [decision list](docs/plans/README.md)
- [suggestions.md](suggestions.md) - concrete proposals; [ideas.md](ideas.md) - speculative/long-term
- [docs/research/](docs/research/) - what OpenBSD/NetBSD had to fix, with commit references
- [docs/plans/](docs/plans/) - one plan per OS component (index: [docs/plans/README.md](docs/plans/README.md))

## Licensing
Everything written for this repository is under the [ISC licence](LICENSE). OpenBSD/NetBSD code is BSD/ISC-style. Preserve all notices. No GPL/CDDL code in the base (see [docs/plans/licensing.md](docs/plans/licensing.md)).
