# PukaraBSD research handoff

Research resumed on 2026-11-30; last updated 2026-12-20. This file records what has been
researched, what could not be reached, and what remains. Design decisions are in the
[plans index](../plans/README.md), not here.

## Outstanding request (mailing lists)

Search the entire OpenBSD mailing-list history, including material missed
because of rate limiting, for security problems, missteps, discussions and
fixes. Each saved mailing-list finding must link to the original individual
message; always link original sources for findings. The upstream index is
<https://www.openbsd.org/mail.html>.

Respect archive servers: use sequential, conservative direct requests, check applicable
robots and terms, honor rate limits and `Retry-After`, and back off or stop on errors. No
month or year has been exhaustively reviewed: the two passes of 2026-12-15 read 746 of the
980 `bugs@` threads a keyword filter marked, out of about 18,600 on disk, and the pass of
2026-12-20 read 395 of 33,780 `tech@` threads. Nothing of `misc@` has been read.

## Research and limitations

- [Mailing-list lessons](openbsd-mailing-list-lessons.md) contain a preliminary
  sample, largely indexed excerpts, and explicitly describe known limitations.
  Findings include the CVS server, reference-count tracing and MPLS cases;
  the last uses an oss-security message, not an OpenBSD project list.
- [List mirror findings](openbsd-list-mirror-findings.md) (2026-12-15): the first pass
  over mail on disk. It covers the 2026 pledge, unveil and kernel errata notices on
  `announce@`, matched to commits, and 142 `bugs@` cases from 2002 to 2018 in seven
  groups, with a list of what was not read. All 91 messages it cites were resolved to
  permanent marc.info links on 2026-12-15.
- [Second pass over bugs@](openbsd-bugs-list-second-pass.md) (2026-12-15): 171 cases (192
  marked threads) from October 2018 to December 2026, once the mirror of `bugs@` was
  complete, and 334 cases (370 threads), which is every older marked thread the first pass
  left. It covers pledge and unveil after the rollout, kernel lifetime and input bugs, the
  hypervisor boundary, network daemons, userland memory errors, filesystem images as
  input, and how reports were handled, including the machine-found reports of 2026. One
  follow-up it cites (Gmane `bugs@` 42274, sent 2026-12-15) was still not on marc.info on
  2026-12-18; add its link with `build/mail-triage/pass2/resolve.py` when it appears.
- [Design discussions on tech@](openbsd-tech-list-pass.md) (2026-12-20): 311 cases (395
  threads, 3,133 messages) from 2002 to 2026, picked by subject from 3,107 marked threads.
  It covers what pledge and unveil are for and which extensions were refused, how exploit
  mitigations were argued and rolled out, privilege tools, signing and updates, the
  parallel kernel, the hypervisor boundary, daemons, and how reports and machine-written
  code were handled, with twelve suggestions for the plans, none decided.
- [Errata history](openbsd-errata-history.md) (2026-12-15): all 61 errata
  pages, 2.0 to 8.0, counted by label, year, component and defect class with
  a keyword classifier whose measured error is stated; the sandboxing
  errata since 2006; 17 kernel errata of 2020 to 2025 linked to their
  `announce@` notices and matched to commits; errata that corrected errata.
- **Access status (2026-12-15):** the maintainer allowed all the archive hosts that day:
  marc.info, www.mail-archive.com, www.openbsd.org, ftp.openbsd.org, lists.openbsd.org,
  www.openwall.com, mail-index.netbsd.org, api.osv.dev and cveawg.mitre.org answer. Robots
  files as read then: marc.info refuses unnamed robots and allows named ones, the
  user-directed Claude agent among them, everything but search (`s=`) and author (`a=`)
  queries, with a crawl delay of one second; ftp.openbsd.org refuses all robots; on
  2026-12-20 the maintainer allowed fetching the errata patches from it all the same (60
  requests, one archive per release, three seconds apart); www.mail-archive.com and www.openwall.com
  allow message pages. All requests so far were sequential, three seconds apart: about 440
  to marc.info and five elsewhere by 2026-12-15, and about 270 more to marc.info for the
  audit of 2026-12-18, and about 200 more for the links of the `tech@` pass on 2026-12-20, with
  no error or rate-limit answer. marc.info's `?i=MESSAGE-ID`
  lookup redirects to the permanent link, but not for messages before about 2004; those
  have to be found through the month and thread listings. GitHub (API, git transport and
  raw.githubusercontent.com) works only while the sandbox holds a valid GitHub App token;
  with an expired one the API returns 401 and raw files
  404. Use the local clones for history.
- The semaphore commit
  <https://github.com/openbsd/src/commit/1957873d2063db11dab780eca75b5e629d1e838d>
  is now recorded as commit-only evidence in [OpenBSD lessons](openbsd-lessons.md).
  The CVE record (CVE-2026-57589, retrieved 2026-12-15) cites the commit and
  no list message. It stays out of the mailing-list document until an original
  message is found.
- **2026-12-18 audit** of the 2026-12-15 documents. Every linked marc.info page was
  fetched and compared with the mirror: two links pointed at replies and are corrected.
  Every case in the second pass was checked again against messages and commits, and about
  thirty statements were corrected, among them a missing fix (the unveil mount-point bug
  of 2024, fixed by `d1d2d0149e8`) and the counts of threads read. The errata classifier
  was sampled a third time, with about one entry in ten wrong. The narrative of the first
  pass was not checked again, only its links and counts. Working files:
  `build/mail-triage/pass2/audit/`.
- 2026-11-30 audit: all 55 cited commits in the research docs exist and now
  link directly. Overstated claims were corrected: PaX "default in 2025",
  msyscall versus pinsyscalls, zero-call-used-regs, rump, fragment counters,
  pw_equal and the vmd leak. 7.9 errata were classified from the
  `openbsd/www` mirror.
- Resolved through upstream code: the `umb(4)` offset report (fixed by
  `ea2a3e6`, 2025-06-05) and the vmd re-exec proposal (`24386e3`,
  2023-04-23). Both messages were read in full on 2026-12-15 and the matches
  confirmed; the replies in those threads are still unread.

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

## Bulk archive sources (surveyed 2026-11-30; the web hosts are reachable since 2026-12-15, NNTP was not tried again)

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
   directory. It is meant to run on the host, because the sandbox has no NNTP egress. It
   was tested against a local mock server. The real run on the host stopped on 2026-12-02
   when Gmane answered "400 Permission denied: Download quota exceeded"; retries that day
   got the same answer, and how the quota resets is not known. On disk (284,754 articles,
   1.8 GB): `gmane.os.netbsd.announce` 758, `gmane.os.netbsd.bugs` 130,502,
   `gmane.os.netbsd.devel.kernel` 60,194, `gmane.os.netbsd.devel.pkgsrc.bugs` 67,599,
   `gmane.os.openbsd.announce` 591 (complete) and `gmane.os.openbsd.bugs` 25,110 of 42,210
   (articles 1 to 28147, to October 2018). No `tech@` or `misc@` yet: most of the quota
   went to NetBSD groups. The fetch was restarted on the host on 2026-12-15 for the
   OpenBSD groups without a quota error: `bugs@` is complete (39,241 articles, 1 to
   42278), and `tech@` since 2026-12-16 (107,273 articles). When resuming, name the
   groups, for example `scripts/fetch-bsd-lists.sh --only 'openbsd\.(tech|bugs)' --yes`.
   The OpenBSD groups have been indexed and partly read (see the findings above); the
   NetBSD groups have not been parsed. Each article is stored as
   `mail-archive/gmane/<group>/articles/<n/1000>/<n>.eml`, with overview TSVs alongside
   and `fetch.log` in `mail-archive/`.
1. Archive hosts are approved (2026-12-15). Track exact archives, dates, pages and gaps,
   and never claim exhaustive coverage. `tech@` is best read from the Gmane mirror, which
   is on disk, with marc.info used only to resolve links and fill gaps.
2. Research incrementally and respectfully. Save findings with original message
   links, verified fix links where available, and precise uncertainty.
3. Errata before 7.9 are classified (see the errata history). Since 2026-12-20
   1,355 errata are compared with the main branch by changed lines
   ([table](openbsd-errata-commits.tsv), section 9 of the history): 1,100 match fully, 117
   not at all. The patches and the scripts (`match.py`, `tsv.py`) are in the git-ignored
   `build/errata-patches/`. Still open: a `git log --grep` pass over a commits-only clone
   for fixes that never became errata. The errata pages of all 61 releases, 2.0 to 8.0, were saved on
   2026-12-15 from the `openbsd/www` mirror at commit `a57cd7d` into the git-ignored
   `build/www-errata/a57cd7d7c6911c87f67a9c2683df81d67d3d6cc4/`, so this needs no network.
   To match an erratum to its commit, read the commit notices on the commit list
   (`https://marc.info/?l=openbsd-cvs&r=1&b=YYYYMM`, 30 per page, newest first) for the
   erratum's date: the notice of a stable-branch commit ends "this is
   errata/N.N/NNN_name.patch.sig" and repeats the message of the commit on the main
   branch. Errata 7.8/016 and 6.6/033 were matched this way; the second showed that an
   erratum's name ("shmget") can differ from the file its commit changes. The working
   files are in `build/mail-triage/pass2/errata/`. 3a. Continue the mirror pass. The
   working files of the 2026-12-15 pass are in the git-ignored
   `build/mail-triage/2026-12-15/`: the article index (`idx.jsonl`), the 554 marked
   threads (`cand.txt`), the 142 read (`selected.txt`), the readers' rules and reports
   (`RULES.md`, `out/`), and the scripts that print articles, check quoted lines against
   the mirror and build the links. The second pass has the same layout in
   `build/mail-triage/pass2/` (older threads) and `build/mail-triage/pass2/new/` (2018 to
   2026), with `resolve.py` for the marc.info lookups. Still unread: 234 marked `bugs@`
   threads after October 2018 (none before), the release announcements, and 2,743 of the
   3,107 marked `tech@` threads. The Gmane fetch restarted on 2026-12-15 finished `bugs@` (articles 1 to
   42278), and `tech@` on 2026-12-16 (107,273 articles, 450 to 111334). `tech@` was
   indexed on 2026-12-20 in the git-ignored `build/mail-triage/tech/`: the article index
   (`idx.jsonl`), the reply threads (`threads.json`), the marked threads (`cand.json`, made
   by `triage.py`), the cases read (`cases.json`), the readers' reports (`out/`), the
   objections to the draft (`chk/`) and the template the document is generated from.
4. Update relevant plans and suggestions where evidence warrants it, validate
   documentation and publish as appropriate.
