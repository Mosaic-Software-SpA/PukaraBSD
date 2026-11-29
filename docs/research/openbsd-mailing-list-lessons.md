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

## Cases

### find(1): terminator at the allocation boundary

- **Misstep:** the `brace_subst` size check did not leave room for the NUL
  terminator when the substitution filled the allocation exactly.
- **Evidence:** the [`tech@` report and proposed patch](https://marc.info/?l=openbsd-tech&m=177910860847865)
  identify the exact-boundary case. The reporter did not establish
  exploitability. [Commit 089ac1e](https://github.com/openbsd/src/commit/089ac1e148d9f24efb559b792a4f31b87ddc9346)
  confirms the upstream fix: grow the buffer on equality as well, preserving
  space for the terminator.
- **nouveauBSD action:** test parser and command-argument expansion at
  capacity minus one, exactly capacity, and capacity plus one; include
  terminators and overflow-safe length arithmetic.

### SysV shared memory: lifetime counter and ABI compatibility

- **Misstep:** a narrow attachment count was also used for kernel object
  lifetime decisions, so wraparound could invalidate those decisions.
- **Evidence:** the [source-changes backport notice](https://www.mail-archive.com/source-changes@openbsd.org/msg163906.html)
  describes the wider internal counter, compatibility conversion and 7.9
  erratum; [commit a5fb7f1](https://github.com/openbsd/src/commit/a5fb7f13442052d928a95e677940ddf915c54239)
  implements a 64-bit kernel count and clamps the exported value to the
  legacy ABI. These are associated upstream changes; the full archived
  discussion was not accessible here.
- **nouveauBSD action:** use checked, sufficiently wide internal lifetime
  counters; keep ABI representation separate and test overflow, fork,
  detach, destruction and conversion boundaries. For agent approvals, a
  display counter must never determine the underlying authority budget.

### SysV semaphores: object lifetime across blocking

- **Misstep and fix:** [commit 1957873](https://github.com/openbsd/src/commit/1957873d2063db11dab780eca75b5e629d1e838d)
  describes a context-switch use-after-free and introduces references around
  operations that may block, with revalidation of the current object.
  A matching full mailing-list thread was not located; this is a commit-only
  finding, not a claim about a discussion.
- **nouveauBSD action:** review every sleep, allocation and copy boundary for
  lifetime and revalidation; stress concurrent removal and interruption in
  tests. Apply this to broker authorization and budget objects too.

### Device-supplied USB offsets

- **Misstep:** a [`bugs@` report](https://marc.info/?l=openbsd-bugs&m=174816898027805)
  flags a potentially wrapping `offset + size` check in `umb(4)`, where the
  values originate in device messages. The indexed excerpt reports a risk and
  suggests checked arithmetic; it does not establish a final fix.
- **nouveauBSD action:** treat peripheral data as adversarial, check lengths
  before arithmetic or copying, and fuzz USB responses at zero, boundary and
  overflow values. Locate the final upstream disposition before describing
  this particular report as fixed.

### pledge policy state under concurrency

- **Misstep/risk:** a [`tech@` locking discussion](https://marc.info/?l=openbsd-tech&m=165645074529032)
  considers protecting pledge and exec-pledge state during concurrent updates.
  [Commit b20cffa](https://github.com/openbsd/src/commit/b20cffafd3a5430b1df20cdcd602d965bf7abbaa)
  protected writes with `ps_mtx` and moved `unveil_destroy()` outside the
  critical section. Its message states only writes are protected and explains
  its monotonic-bit assumption; this is not evidence that a specific exploit
  was demonstrated.
- **nouveauBSD action:** document exact concurrency and atomicity invariants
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
- **nouveauBSD action:** consider non-transferable kernel-backed handles for
  scoped broker operations, with explicit inheritance, revocation and cleanup.
  A handle alone does not enforce counts; the shared budget must still be
  enforced independently.

### LibreSSL reset lifecycle

- **Misstep:** [`announce@`](https://marc.info/?l=openbsd-announce&m=168519336831249)
  says double-free or use-after-free could occur after `SSL_clear(3)` and
  announces LibreSSL 3.6.3 and 3.7.3 with fixes. The indexed notice does not
  explain the precise root cause, so it is not inferred here.
- **nouveauBSD action:** test reset, reuse, partial initialization and
  destruction sequences under memory sanitizers; audit cleanup ownership and
  review upstream fixes before importing cryptographic components.

### vmd re-execution proposal

- **Risk discussed:** the [`tech@` proposal](https://marc.info/?l=openbsd-tech&m=168176310827442)
  says fork-only VM processes inherited address space and global state; it
  proposes re-execution and updates confinement around executable access.
  We have not matched this specific proposal to a final commit.
- **nouveauBSD action:** review inherited descriptors, credentials, mappings
  and process state when spawning workers; explicitly set `execpromises`
  and verify sandbox behavior after exec.

## Research follow-up and responsible access

- Obtain complete threads and follow-ups, verify the USB and vmd outcomes,
  and check release/branch backports against upstream evidence.
- Continue with `bugs@`, `tech@`, `announce@`, and source-changes by targeted
  queries, not blanket crawling. Archive and commit material are distinct
  evidence; retain exact links and mark uncertain conclusions.
- When directly accessing an archive, make sequential, low-frequency requests;
  check applicable robots and published terms, respect `Retry-After` and
  explicit rate limits, and back off or stop on errors. Cache citations and
  avoid repeated downloads. Search-index excerpts can be incomplete or stale.
