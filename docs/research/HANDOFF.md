# nouveauBSD research handoff

Research resumed on 2026-11-30. This file records what has been researched, what
could not be reached, and what remains. Design decisions are in the
[plans index](../plans/README.md), not here.

## Outstanding request (mailing lists)

Search the entire OpenBSD mailing-list history, including material missed
because of rate limiting, for security problems, missteps, discussions and
fixes. Each saved mailing-list finding must link to the original individual
message; always link original sources for findings. The upstream index is
<https://www.openbsd.org/mail.html>.

Respect archive servers: use sequential, conservative direct requests, check
applicable robots and terms, honor rate limits and `Retry-After`, and back off
or stop on errors. No month or year has been exhaustively reviewed.

## Research and limitations

- [Mailing-list lessons](openbsd-mailing-list-lessons.md) contain a preliminary
  sample, largely indexed excerpts, and explicitly describe known limitations.
  Findings include the CVS server, reference-count tracing and MPLS cases;
  the last uses an oss-security message, not an OpenBSD project list.
- **Access status (2026-11-30):** GitHub (API, git transport and
  raw.githubusercontent.com) works. marc.info, www.mail-archive.com,
  www.openbsd.org, www.openwall.com, the OpenBSD patch mirrors, osv.dev and
  the CVE API all return the sandbox proxy's "Approval required" 403. These
  are pending sandbox approvals on the host (`sbx policy approval ls`), not
  DNS failures. Server-side web search works but returns index excerpts only.
  Unauthenticated GitHub API quota is 60 requests per hour. Use the git
  transport for bulk history instead.
- The semaphore commit
  <https://github.com/openbsd/src/commit/1957873d2063db11dab780eca75b5e629d1e838d>
  is now recorded as commit-only evidence in [OpenBSD lessons](openbsd-lessons.md).
  Aggregators list it as CVE-2026-57589; the CVE record was not retrieved.
  It stays out of the mailing-list document until an original message is found.
- 2026-11-30 audit: all 55 cited commits in the research docs exist and now
  link directly. Overstated claims were corrected: PaX "default in 2025",
  msyscall versus pinsyscalls, zero-call-used-regs, rump, fragment counters,
  pw_equal and the vmd leak. 7.9 errata were classified from the
  `openbsd/www` mirror.
- Resolved through upstream code: the `umb(4)` offset report (fixed by
  `ea2a3e6`, 2025-06-05) and the vmd re-exec proposal (`24386e3`,
  2023-04-23). Both matches rest on content and timing; the full threads are
  still unread.

- [Scope survey](scope-survey.md): size, interface surface, commit rate,
  contributor concentration and bug-fix load of both trees, measured from the
  local `openbsd-src/` and `netbsd-src/` clones on 2026-11-30.

- [Agent isolation survey](agent-isolation-survey.md): how other systems confine
  agents, approve actions without a secure desktop, and delegate resource limits.
  Many vendor pages were blocked, so those claims are marked excerpt only.
- [Agentic distribution survey](agentic-distro-survey.md): what Omarchy and
  Bluefin ship for agents and what their users asked for. GitHub Discussions
  were not searchable.

- [Jails exploration](jails-exploration.md): what FreeBSD jails enforce, what a
  port would cost, their advisory history, and four options for cell isolation.

- **Code index (2026-11-30):** `openbsd-src/` at `5da2b32c6c` is indexed in the
  local tessera code atlas under the name `openbsd-src` (41,433 files, 445,782
  symbols). It is outside this repository's scope, so queries need `--all`, for
  example `tessera code search pledge_recvfd --repo openbsd-src --all`. The
  index points at code; confirm against the file before citing. `netbsd-src/`
  is deliberately not indexed: it is reference-only (decision A) and would not
  fit the index database beside OpenBSD. Search it with `grep` and `git log`.

## Bulk archive sources (surveyed 2026-11-30, none reachable from the sandbox yet)

| Source | Bulk access | Header quality | Notes |
|---|---|---|---|
| OpenBSD Majordomo, `lists.openbsd.org` (official) | `archive-get <list> YYYYMM` returns a month as mbox, by web form or by mail to majordomo@openbsd.org | Original | Best first try, at roughly one request per list-month. How far back the archives go is unverified. |
| Gmane NNTP, `news.gmane.io` (`gmane.os.openbsd.*`) | NNTP article range, resumable | Full (Message-ID, References) | Needs raw TCP/119. The sandbox has no DNS for it. A full gmane.* torrent snapshot (2.1 TB, 2025-09-28) exists via pugleaf.net. |
| marc.info | No documented export; scraping only | Reconstructed (no Message-ID, obfuscated addresses) | Month pages list thread heads only, so threads must be walked. Third-party scrapers use a 1-2 s delay. Use only to fill gaps, and keep `m=` IDs for citations. |
| mail-index.netbsd.org (official NetBSD) | HTML per message | Subject/From/To/Date only | Goes back further than Gmane or marc. |

The [alphalinux/mailing-list-archives](https://github.com/alphalinux/mailing-list-archives)
repository has worked scrapers for all four and a `SOURCES.md` comparing them.
Treat its scripts as untrusted reference code.

## Next steps when authorized

0. `scripts/fetch-bsd-lists.sh` mirrors `gmane.os.openbsd.*`, `gmane.os.netbsd.*` and
   `gmane.comp.security.openssh.*` over NNTP into the git-ignored `mail-archive/`
   directory. It is meant to run on the host, because the sandbox has no NNTP egress.
   It was tested against a local mock server; a real run on the host was in progress on
   2026-11-30 (about 62,000 articles fetched at roughly 2 per second, with
   `gmane.os.netbsd.announce` complete and `gmane.os.netbsd.bugs` under way). Nothing
   downloaded has been parsed yet. Each article is
   stored as `mail-archive/gmane/<group>/articles/<n/1000>/<n>.eml`, with overview
   TSVs alongside and `fetch.log` in `mail-archive/`.
1. Approve archive hosts in the sandbox policy, or provide a permitted local
   archival dataset; track exact archives, dates, pages and gaps. If
   unavailable, report the blocker rather than claiming exhaustive coverage.
2. Research incrementally and respectfully. Save findings with original message
   links, verified fix links where available, and precise uncertainty.
3. Classify errata before 7.9 from the `openbsd/www` mirror, and run a
   `git log --grep` pass over a commits-only clone.
4. Update relevant plans and suggestions where evidence warrants it, validate
   documentation and publish as appropriate.
