# OpenBSD mailing-list lessons

## Scope and method

OpenBSD's [mailing-list index](https://www.openbsd.org/mail.html) identifies
[`bugs@`](https://marc.info/?l=openbsd-bugs) for reports and follow-up,
[`tech@`](https://marc.info/?l=openbsd-tech) for development and patch
discussion, and [`announce@`](https://marc.info/?l=openbsd-announce) for
advisories. Security reports are handled privately, so public archives cannot
be a complete record. The index was inspected through the
[OpenBSD www mirror](https://github.com/openbsd/www/blob/d93ce957953c2a887580f629eafa711e4278878a/mail.html);
individual archive excerpts were found through a search index because direct
archive access failed in this environment. Commits were inspected separately.
This is a small, non-exhaustive sample; indexed excerpts are not complete
threads. Do not equate a proposed patch with a merged fix without corroboration.

On 2026-12-15 the archive hosts became reachable, and the ten archive
messages cited below were fetched and read in full. Every claim made from the
excerpts held; four entries gained detail and say so.

Cases read from complete messages in the local Gmane mirror (`bugs@` 2002 to
2018 and the 2026 `announce@` errata notices) are in the
[list mirror findings](openbsd-list-mirror-findings.md). The
[second pass](openbsd-bugs-list-second-pass.md) continues to December 2026,
the [pass over `tech@`](openbsd-tech-list-pass.md) covers design discussions,
and the [errata history](openbsd-errata-history.md) counts every errata page
since 2.0.

## Cases

### find(1): terminator at the allocation boundary

- **Misstep:** the `brace_subst` size check did not leave room for the NUL
  terminator when the substitution filled the allocation exactly.
- **Evidence:** the [`tech@` report and proposed patch](https://marc.info/?l=openbsd-tech&m=177910860847865)
  identify the exact-boundary case. The reporter did not establish
  exploitability. [Commit 089ac1e](https://github.com/openbsd/src/commit/089ac1e148d9f24efb559b792a4f31b87ddc9346)
  confirms the upstream fix: grow the buffer on equality as well, preserving
  space for the terminator.
- **PukaraBSD action:** test parser and command-argument expansion at
  capacity minus one, exactly capacity, and capacity plus one; include
  terminators and overflow-safe length arithmetic.

### SysV shared memory: lifetime counter and ABI compatibility

- **Misstep:** a narrow attachment count was also used for kernel object
  lifetime decisions, so wraparound could invalidate those decisions.
- **Evidence:** the [source-changes backport notice](https://www.mail-archive.com/source-changes@openbsd.org/msg163906.html)
  describes the wider internal counter, compatibility conversion and 7.9
  erratum; [commit a5fb7f1](https://github.com/openbsd/src/commit/a5fb7f13442052d928a95e677940ddf915c54239)
  implements a 64-bit kernel count and clamps the exported value to the
  legacy ABI. The notice, read in full on 2026-12-15, is the commit of that
  change to the `OPENBSD_7_9` branch on 2026-09-27 and names it as
  `errata/7.9/026_sysvipc.patch.sig`; no discussion follows it in the
  archive. The official
  [7.9 errata](https://www.openbsd.org/errata79.html#p018_shmat) list
  erratum 018 ("Prevent integer overflow in shmat", RELIABILITY,
  2026-09-14) and erratum 026 (reference-counting use-after-free, SECURITY,
  2026-09-30). Secondary press reports say the overflow was later chained
  into a public local-root exploit; the primary write-up was not retrieved.
- **PukaraBSD action:** use checked, sufficiently wide internal lifetime
  counters; keep ABI representation separate and test overflow, fork,
  detach, destruction and conversion boundaries. For agent approvals, a
  display counter must never determine the underlying authority budget.

### Device-supplied USB offsets

- **Misstep and fix:** a [`bugs@` report](https://marc.info/?l=openbsd-bugs&m=174816898027805)
  (archive timestamp 2025-05-25) flags a potentially wrapping `offset + size`
  check in `umb(4)`, where the values come from device messages.
  [Commit ea2a3e6](https://github.com/openbsd/src/commit/ea2a3e6e59dfb51eb08f76e8df69e0b2358c91b1)
  (2025-06-05) replaces `inlen >= offs + sz` in `umb_getinfobuf()` with
  64-bit arithmetic and always clears the output buffer. Related commits
  validate a device-supplied prefix length
  ([bd1b66f](https://github.com/openbsd/src/commit/bd1b66ffebcda0453ad9f606516a5d20b14bbe6e))
  and NCM header offsets
  ([a3912f8](https://github.com/openbsd/src/commit/a3912f8462f6ae021ae1541619b56ce82a3c4697)).
  These commits credit Robert Morris and Pierre Pronchery. The report, read
  in full on 2026-12-15, is from Pierre Pronchery, who had ported the driver
  to FreeBSD; it relays FreeBSD bug 284906 and quotes the same
  `inlen >= offs + sz` check, so the match is confirmed.
- **PukaraBSD action:** treat peripheral data as adversarial, check lengths
  before arithmetic or copying, widen arithmetic before comparing, and fuzz
  USB responses at zero, boundary and overflow values.

### pledge policy state under concurrency

- **Misstep/risk:** a [`tech@` locking discussion](https://marc.info/?l=openbsd-tech&m=165645074529032)
  considers protecting pledge and exec-pledge state during concurrent updates.
  [Commit b20cffa](https://github.com/openbsd/src/commit/b20cffafd3a5430b1df20cdcd602d965bf7abbaa)
  protected writes with `ps_mtx` and moved `unveil_destroy()` outside the
  critical section. Its message states only writes are protected and explains
  its monotonic-bit assumption; this is not evidence that a specific exploit
  was demonstrated.
- **PukaraBSD action:** document exact concurrency and atomicity invariants
  instead of assuming this upstream locking pattern is enough for a
  multi-use counter. Count reservation requires its own shared atomic and
  durable enforcement, tested across threads, forks and restarts.

### VM ownership: IDs versus capabilities

- **Misstep/risk:** the [vmm `tech@` proposal](https://marc.info/?l=openbsd-tech&m=178576796041205)
  contrasts numeric VM identifiers with possession of a per-VM descriptor.
  [Commit fe0f379](https://github.com/openbsd/src/commit/fe0f37903410f169161a237544c2af6df1c576db)
  moved VM ownership to descriptors, tying VM lifetime to users and initially
  disallowing descriptor passing over sockets. This is a security-relevant
  design improvement, not a documented vulnerability in that thread.
- **PukaraBSD action:** consider non-transferable kernel-backed handles for
  scoped broker operations, with explicit inheritance, revocation and cleanup.
  A handle alone does not enforce counts; the shared budget must still be
  enforced independently.

### LibreSSL reset lifecycle

- **Misstep:** [`announce@`](https://marc.info/?l=openbsd-announce&m=168519336831249)
  says double-free or use-after-free could occur after `SSL_clear(3)` and
  announces LibreSSL 3.6.3 and 3.7.3 with fixes. The notice, read in full,
  does not explain the precise root cause, so it is not inferred here. In `-current`,
  [commit 57f93a0](https://github.com/openbsd/src/commit/57f93a0c9b9e238370e028633aa58de8fdcf4bca)
  (2023-05-26) moves `verified_chain` from `SSL` to `SSL_HANDSHAKE` as "a
  better version of the fix for the missing pointer invalidation", noting
  that the errata got a minimal fix. The errata patch was not reviewed.
- **PukaraBSD action:** test reset, reuse, partial initialization and
  destruction sequences under memory sanitizers; audit cleanup ownership and
  review upstream fixes before importing cryptographic components.

### vmd re-execution

- **Risk discussed and change:** the [`tech@` proposal](https://marc.info/?l=openbsd-tech&m=168176310827442)
  (2023-04-17) says fork-only VM processes inherited address space and global
  state; it proposes re-execution and updates confinement around executable
  access. Six days later,
  [commit 24386e3](https://github.com/openbsd/src/commit/24386e31c854f991d6fdd6ec96c78647f310c98d)
  ("teach vmm process how to exec") makes vmd launch VM children with
  `execvp(2)` for fresh address spaces, adds `unveil(2)` to the vmm and vm
  processes, and requires launching vmd by absolute path. The proposal, read
  in full on 2026-12-15, describes exactly these points and adds the "exec"
  pledge promise for the vmm process; its replies were not read. Earlier, similar
  fork-plus-exec changes in shared `proc.c` code
  ([a7dbf4a](https://github.com/openbsd/src/commit/a7dbf4aec697eadee0b905bf9852905060c8cc4e))
  cite fresh address spaces for ASLR and stack-protector randomization.
- **PukaraBSD action:** review inherited descriptors, credentials, mappings
  and process state when spawning workers; explicitly set `execpromises`
  and verify sandbox behavior after exec.

### CVS server heap overflow (2004)

- **Misstep and fix:** an [OpenBSD security-announce message](https://marc.info/?l=openbsd-security-announce&m=108508894405639)
  reports a heap overflow in CVS server request processing. It states that
  malformed client requests could cause code to run with server privileges
  and that fixes were available for current and the supported stable branches.
  The message, read in full, gives the identifier CAN-2004-0396 and the two
  errata patches; it does not say whether the service was enabled by default
  or explain the precise code-level error.
- **PukaraBSD action:** minimize network-facing services, isolate parsers
  from privileged helpers, and fuzz malformed request sequences; verify that
  fixes reach every supported release branch.

### Reference-count tracing race (2026)

- **Misstep and fix:** the original [source-changes message](https://www.mail-archive.com/source-changes@openbsd.org/msg161394.html)
  describes two CPUs decrementing a reference count while tracing reads an
  index from an object that another CPU could free. It reports observed
  crashes during experimental testing and moves the index read before the
  decrement with a memory barrier. The matching
  [commit d92f77d](https://github.com/openbsd/src/commit/d92f77debe97435afd2c2424fd483ba484071ec9)
  corroborates the message. No exploitability claim is made.
- **PukaraBSD action:** include instrumentation and logging paths in lifetime
  reviews; stress simultaneous reference releases with tracing enabled.
  Apply the same review to authorization-budget audit hooks.

### MPLS error-path stack disclosure (2026)

- **Misstep and fix:** the researcher's original
  [oss-security mailing-list report](https://www.openwall.com/lists/oss-security/2026/06/19/3)
  describes an out-of-bounds read in an MPLS error path. This is a
  cross-project security list, not an OpenBSD project list.
  [OpenBSD commit 6a23123](https://github.com/openbsd/src/commit/6a23123ec05f1eb29cfcaae0f3a468b2e1983cfd)
  drops the malformed no-bottom-of-stack case. The report, read in full on
  2026-12-15, gives CVE-2026-56099, says one four-byte label entry past a
  16-entry array is copied into the ICMP error sent back, and limits the
  affected versions to `-current` before 2026-06-18. Replies were not read.
- **PukaraBSD action:** fuzz both error and success paths at maximum protocol
  nesting and missing-terminator boundaries; test that no kernel bytes are
  copied into network replies.

## Research follow-up and responsible access

- The cited messages have been read in full (2026-12-15) and the USB and vmd
  matches confirmed. Still to do: the replies in those threads, and release
  and branch backports against upstream evidence.
- The full history has **not** been searched. Until 2026-12-15 direct archive
  access was blocked and search-index queries gave excerpts only.
  No monthly archive or year is certified fully reviewed. Research to date
  includes selected indexed messages from 2004, 2022, 2023, 2025 and 2026,
  and, from the local mirror, 746 keyword-selected `bugs@` threads from 2002
  to 2026.
- Several searches previously rate-limited were retried sequentially via the
  search index; the semaphore commit still lacks a located original list
  message and is excluded from this mailing-list findings document until one
  can be verified. Its CVE record (CVE-2026-57589, read on 2026-12-15) cites
  the commit itself and no list message.
- What the hosts' robots files allow, as read on 2026-12-15: marc.info
  refuses unnamed robots, and allows named ones (the user-directed Claude
  agent among them) everything except search and author queries, with one
  second between requests; www.mail-archive.com and www.openwall.com allow
  message pages; ftp.openbsd.org refuses all robots; the errata
  patches were fetched on 2026-12-20 with the maintainer's permission.
- Continue with `bugs@`, `tech@`, `announce@`, and source-changes by targeted
  queries, not blanket crawling. Archive and commit material are distinct
  evidence; retain exact links and mark uncertain conclusions.
- For each new archival finding, cite the original individual message, not
  merely an archive index, search result, or secondary summary. Link a
  corresponding upstream fix when verified; otherwise label its status
  unknown. Never fabricate a message link.
- When directly accessing an archive, make sequential, low-frequency requests;
  check applicable robots and published terms, respect `Retry-After` and
  explicit rate limits, and back off or stop on errors. Cache citations and
  avoid repeated downloads. Search-index excerpts can be incomplete or stale.
