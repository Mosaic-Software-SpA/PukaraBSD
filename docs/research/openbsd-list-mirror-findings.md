# OpenBSD list mirror findings: bugs@ 2002 to 2018, announce@ 2026

This is the first pass over mail that is on disk, not found through a search
index. It adds to the [mailing-list lessons](openbsd-mailing-list-lessons.md),
which hold the earlier sampled cases. Nothing here is a design decision; those
are in the [plans index](../plans/README.md).

## Scope and method

- **Source.** The local, git-ignored `mail-archive/` mirror that
  `scripts/fetch-bsd-lists.sh` filled from Gmane over NNTP until Gmane
  refused further downloads on 2026-12-02 ("Download quota exceeded").
- **What the mirror holds for OpenBSD.** `gmane.os.openbsd.bugs` articles 1 to
  28147 (25,110 files, August 2002 to October 2018; the group has 42,210
  articles) and all 591 articles of `gmane.os.openbsd.announce` (2002 to
  November 2026, with nothing from 2011, and nothing between July 2016 and
  February 2020). There is no `tech@`, `misc@` or `source-changes@` on disk.
- **Triage.** Every OpenBSD article was indexed. A 46-term keyword filter
  (overflow, use after free, race condition, CVE numbers and similar) over
  subjects and unquoted body text marked 554 `bugs@` threads. Of those, 142
  were chosen by subject and read in full: 620 messages. The other 412 marked
  threads, and every unmarked thread, were not read.
- **Result.** 50 threads describe a security problem, 60 a robustness bug
  with no attacker shown, 19 a report that was wrong or rejected, and 13 were
  not about security. A fix commit was named for 90 of the 110 real bugs, some of them
  matched by date and change only. The cases below are the ones with a lesson for this project.
- **Checking.** Reader agents quoted 411 body lines; each quote was compared
  by script with the cited line of the mirrored message, and each cited commit
  was looked up in the full-history `openbsd-src/` clone. The cases below were
  then re-read against those quotes and commit messages.
- **Links.** Each message link is marc.info's Message-ID lookup for the
  Message-ID in the mirrored article. marc.info refuses requests from the
  sandbox, so **no message link here has been opened**; the Gmane article
  number beside it locates the same message in the mirror. Commit links were
  checked against the local clone, not against GitHub.
- **Matching.** "Fix" means the commit cites the report, the reporter or the
  PR number, unless the entry says the match rests on date and change alone.

## 1. Errata notices on announce@ in 2026: pledge, unveil and nearby kernel code

The notices are a few lines each and point at the errata pages. The erratum
numbers and descriptions below come from
[`errata78.html`](https://github.com/openbsd/www/blob/a57cd7d7c6911c87f67a9c2683df81d67d3d6cc4/errata78.html) and
[`errata80.html`](https://github.com/openbsd/www/blob/a57cd7d7c6911c87f67a9c2683df81d67d3d6cc4/errata80.html) in the
`openbsd/www` mirror at commit `a57cd7d`, fetched on 2026-12-15. The errata
patch files themselves were not read; the commits are the matching changes in
`-current`.

- **pledge "tmppath" removed.** Three notices in six days
  ([announce@ 2026-02-27, Gmane 565](https://marc.info/?i=aaIIoedkCA1NAaZx@t430s.bluhm.invalid), [announce@ 2026-03-02, Gmane 566](https://marc.info/?i=aaX0-b5Hh1XrWOJO@t430s.bluhm.invalid), [announce@ 2026-03-04, Gmane 567](https://marc.info/?i=aahjxEglo9D4fPe3@t430s.bluhm.invalid)) cover 7.8 errata 015, 017 and 018. Base programs
  stopped using the promise (for example [74811a55db](https://github.com/openbsd/src/commit/74811a55db1e8f2c1d8cfe286b031e923f6f19a1) (2026-02-18)), the kernel then
  made it return `EINVAL` ([c883e836f4](https://github.com/openbsd/src/commit/c883e836f48a8ca9ee3be9de6ebf4b36751f2196) (2026-02-26); its message says the removal was
  prompted by a report and that no compatible emulation was possible), and `pledge_namei()` stopped canonicalising paths, which the
  commit calls "a little bit like a TOCTOU", while refusing `..` under the
  zoneinfo directory ([afd18cc2b3](https://github.com/openbsd/src/commit/afd18cc2b31ac8698af53366d0d3b9ef5f9bfa11) (2026-03-02)). The new check had a wrongly nested
  `break`, fixed the next day ([2693b9a5a1](https://github.com/openbsd/src/commit/2693b9a5a16d48c2fe67fc4886f35938f13c77c4) (2026-03-03)). The third notice warns that
  ports may need updating before the new kernel is used; erratum 018 lists 16
  ports, among them Firefox and Chromium, that had to be rebuilt first. Within a week the
  libc special files moved behind a separate `__pledge_open(2)` entry point
  whose descriptors cannot be written, changed or passed
  ([5dbe1e3f45](https://github.com/openbsd/src/commit/5dbe1e3f450a186975449ab61d7f4a5bc9c6e6a8) (2026-03-08), [a13048d8f4](https://github.com/openbsd/src/commit/a13048d8f4539e63d23a77a5d72f5c4cb92ca928) (2026-03-09)).
  *For PukaraBSD:* a path exception inside a sandbox promise is a second
  policy engine with its own lookup races. Cell policy should have no
  "special path" exceptions; where libc needs fixed files, use a distinct
  entry point and restricted descriptors.
- **pledge "recvfd" killed the receiver.** [announce@ 2026-03-13, Gmane 569](https://marc.info/?i=abQ71C-FkLrZmwF9@t430s.bluhm.invalid); erratum 7.8/022. A pledged
  process that was sent a descriptor of a forbidden kind was killed. It now
  gets `EPERM` ([7ed008f956](https://github.com/openbsd/src/commit/7ed008f9564d36435bd789cd2da574d6a032ea7a) (2026-03-13), whose message names the errata).
  *For PukaraBSD:* when a peer supplies the input that breaks policy,
  kill-on-violation lets the sender choose the victim. Descriptor passing
  between a broker and a cell must fail the one operation instead.
- **Blocked sysctl diagnostic raced in pty(4).** [announce@ 2026-02-27, Gmane 565](https://marc.info/?i=aaIIoedkCA1NAaZx@t430s.bluhm.invalid); erratum 7.8/016:
  "sysctl requests blocked by pledge(2) create a diagnostic message which
  races inside pty(4) and possibly crashes." No matching commit was
  identified (searched `kern_pledge.c`, `kern_sysctl.c`, `tty_pty.c`,
  `subr_prf.c` and `subr_log.c` from 2026-02-10 to 2026-03-01).
  *For PukaraBSD:* the code that reports a denial runs in the denied
  process's context and is attack surface.
- **unveil across mount points.** [announce@ 2026-03-04, Gmane 567](https://marc.info/?i=aahjxEglo9D4fPe3@t430s.bluhm.invalid); erratum 7.8/019. A path starting
  with `..` from an unveiled directory that is a mount point could be checked
  against the wrong unveil ([b85dd4aff9](https://github.com/openbsd/src/commit/b85dd4aff9bc3043b3d37b030387f5ece8c2c5b9) (2026-03-03)). Nine days after the notice a
  second case was fixed, a mount point on top of a mount point missing the
  unveil of `/` ([d1d2d0149e](https://github.com/openbsd/src/commit/d1d2d0149e8d1bcbf850c86c17b6f28a14b8b4a7) (2026-03-13)); no erratum for it was identified.
- **unveil lookups that never end.** [announce@ 2026-11-04, Gmane 601](https://marc.info/?i=auuv0WR05XtppvCS@t430s.bluhm.invalid); 8.0 erratum 009. A particular
  set of unveils made the cover search loop forever; the walk is now bounded
  ([75aeab2820](https://github.com/openbsd/src/commit/75aeab2820349d6c0d785c1c1bd3a4271a8f83a9) (2026-11-04), dated the day before the notice). Two weeks earlier the
  same function got a missing root-vnode check for chroot
  ([41b240397b](https://github.com/openbsd/src/commit/41b240397b6e6d2a48046ac7b8ac5f6fedc29643) (2026-10-22)).
- **pledge name lookup with no promise set.** [announce@ 2026-08-22, Gmane 587](https://marc.info/?i=aok1XakCzUhrvKc9@t430s.bluhm.invalid); erratum 7.8/047, "A
  race in pledge(2) namei check could trigger a kernel panic." The matching
  change makes `pledge_namei()` stop panicking when `ni_pledge` is unset
  ([ae3832a137](https://github.com/openbsd/src/commit/ae3832a137130ad6d04943c9a0018d26e52dad76) (2026-08-15)). The same panic string appears in a 2018 report in
  section 2.
- **Process group pointer copied at fork.** [announce@ 2026-04-15, Gmane 577](https://marc.info/?i=ad_tUMxX5DyKlPBc@t430s.bluhm.invalid); erratum 7.8/031. The
  child received the parent's `ps_pgrp` pointer before fork finished, another
  process could change the group meanwhile, and the stale pointer could be
  raced in the pool cache ([443dd5519a](https://github.com/openbsd/src/commit/443dd5519a128d63a206302f7338eaef025b8076) (2026-04-15), whose message credits an outside
  researcher, calls the attack AI-generated and names the errata).
  *For PukaraBSD:* audit every pointer in the copied region of the process
  structure for a reference that the copy does not take.
- **Session ioctls on the pty master.** [announce@ 2026-11-18, Gmane 604](https://marc.info/?i=av3DXZ3z9XsxPeth@t430s.bluhm.invalid); 8.0 erratum 021.
  `TIOCSCTTY`, `TIOCNOTTY` and `TIOCSPGRP` on a pty master could leave
  sessions incoherent and lead to a use-after-free; all three now return
  `ENOTTY` ([b0b2b1ffe9](https://github.com/openbsd/src/commit/b0b2b1ffe9fdfbc83a3f863d866a44044d883aea) (2026-11-10)).
- **kqueue process filter against exit.** [announce@ 2026-11-18, Gmane 604](https://marc.info/?i=av3DXZ3z9XsxPeth@t430s.bluhm.invalid); 8.0 erratum 022. The
  project's first fix, by lock reordering ([e8044e66c0](https://github.com/openbsd/src/commit/e8044e66c0fd8cabc0f5096bf34e220bd75e5763) (2026-10-22)), was backed out
  four days later ([f4f76ba4f3](https://github.com/openbsd/src/commit/f4f76ba4f32be291d8d87611a675b0e1ed061d1c) (2026-10-26)). The final fix takes a process reference
  and its message says the patch came from the reporter ([4112720b94](https://github.com/openbsd/src/commit/4112720b9484adea19b5d2c5525b08be6066bf95) (2026-11-05)).
- **Advisory locks on a device during revoke.** [announce@ 2026-11-26, Gmane 605](https://marc.info/?i=awgpvyS2loqV9M85@t430s.bluhm.invalid); 8.0 erratum 023
  ([d60cc263cd](https://github.com/openbsd/src/commit/d60cc263cd788faca593c83337a33ecd50372bdb) (2026-11-13)).

The commit messages for the last three name the same outside reporter, and
they show both outcomes of a patch that arrives with a report. For the pty
and device-lock bugs the patch was not used: one "made the situation worse",
the other "addressed one race, introduced another, and left the vnode
lifetime problem unfixed". For kqueue the reporter's patch replaced the
project's own first attempt.
*For PukaraBSD:* neither a reporter's patch nor a maintainer's first fix is
reliable for a lifetime bug. Vulnerability response should require a written
root cause and a regression test before any such fix is taken.

## 2. Rolling out pledge and unveil, 2015 to 2018 (bugs@)

These are reports from the months after each mechanism reached the tree. They
show how a new sandbox breaks working programs.

- **usermod wiped password hashes.** [bugs@ 2016-05-02, Gmane 23386](https://marc.info/?i=20160502101805.GA9597@skoll.helheim.local), [bugs@ 2016-05-02, Gmane 23393](https://marc.info/?i=5727C774.4010000@pettijohn-web.com). Once `user(8)` was
  pledged ([d79ad1b7d9](https://github.com/openbsd/src/commit/d79ad1b7d9f60f10562f4ce10f07702d29ba559c) (2016-04-26)), `getpwnam(3)` no longer returned the hash, and
  `usermod -s` wrote the entry back with `*` in its place. Fix a week later
  with `getpwnam_shadow(3)` before pledging ([716c272b16](https://github.com/openbsd/src/commit/716c272b16e98a852f63d814e666ff1349874d08) (2016-05-03)).
  *For PukaraBSD:* a sandbox changes what library calls return. Any tool that
  reads a record and writes it back needs a round-trip test under the
  sandbox.
- **A missing include emptied a promise.** [bugs@ 2015-12-27, Gmane 22747](https://marc.info/?i=def1e5ef12ebdf35@phobos.wickedbsd.net), [bugs@ 2015-12-27, Gmane 22750](https://marc.info/?i=20151227162711.GA2193@math.ethz.ch). The "audio"
  ioctl checks were wrapped in `#if NAUDIO > 0` without including `audio.h`
  ([39b22fbb58](https://github.com/openbsd/src/commit/39b22fbb580052c72b074adabb130b1121ee3a38) (2015-12-27)), so the condition was false and `sndiod` was killed. Fixed
  the same day ([2f3f751f14](https://github.com/openbsd/src/commit/2f3f751f14e364e580d15477647188ecd364882c) (2015-12-27)). It failed closed, but a preprocessor test
  on an undefined name removed policy code with no warning.
  *For PukaraBSD:* build policy code with `-Wundef` or equivalent, and test
  each promise with a program that needs it.
- **gzip lost file ownership silently.** [bugs@ 2016-06-08, Gmane 23658](https://marc.info/?i=CACxPiz20K7GS_9vWqs%3Dfydiw9MKuLbZGG4E-eJAa4MY-4xSPqw@mail.gmail.com), [bugs@ 2016-06-08, Gmane 23662](https://marc.info/?i=58cb0fb411333e2cf8c4e5c1@tedunangst.com). Under pledge,
  `fchown(2)` returned `EPERM`, gzip ignored the error, and rotated logs
  became `root:wheel`. A "chown" promise was added later
  ([1eacd88933](https://github.com/openbsd/src/commit/1eacd88933d1d200f8cda199641ece0107aa3c81) (2016-07-14); the commit changes gzip but does not name the report).
- **Error paths miss promises.** [bugs@ 2015-11-05, Gmane 22448](https://marc.info/?i=20151105144222.GA6266@hydrogen.unobtanium.de). `kvm_mkdb` was killed only when
  `/var` was full and it took its retry path ([7a1953db5c](https://github.com/openbsd/src/commit/7a1953db5c956d0c2878238b00023650322bc63d) (2015-11-05), then
  [36246103e9](https://github.com/openbsd/src/commit/36246103e97cecd8c26896be8ca2729c847dea66) (2015-11-08)).
- **A library opened the terminal behind the program.** [bugs@ 2017-06-06, Gmane 25329](https://marc.info/?i=20170606111825.GA41082@largo.jsg.id.au),
  [bugs@ 2017-06-11, Gmane 25349](https://marc.info/?i=zJZUK6f68GdaWFPiH1CWBLylOywAfeSf@hippo.sing.id.au). With a passphrase-protected key, libcrypto's default callback
  opened `/dev/tty` inside pledged `httpd`, which was killed. Developers
  called it a library bug; libtls now installs its own callback
  ([a192468a6a](https://github.com/openbsd/src/commit/a192468a6a296bf47a6f2939ab2280c765a76555) (2017-06-22)).
- **Kernel work checked against the wrong process.** [bugs@ 2018-08-11, Gmane 27778](https://marc.info/?i=20180811164426.GA8687@ted.stsp.name), [bugs@ 2018-08-11, Gmane 27781](https://marc.info/?i=97485.1534024634@cvs.openbsd.org).
  Bringing an interface up loaded firmware through `namei()` in the context
  of pledged `slaacd` and panicked with "ni_pledge". Kernel-internal lookups
  now skip userland checks ([5b01da033d](https://github.com/openbsd/src/commit/5b01da033d3e7625334143b81090ecba250d1035) (2018-08-13)).
  *For PukaraBSD:* kernel file access made on nobody's behalf must not
  inherit the current process's cell policy, and must be marked as such at
  the call site.
- **Old userland on a new kernel.** [bugs@ 2015-10-18, Gmane 22358](https://marc.info/?i=20151018210458.GI15283@acyclic.org). A new promise in the kernel
  killed binaries built before it existed. [bugs@ 2015-12-01, Gmane 22614](https://marc.info/?i=20151201130933.GA2073@gutsman.lotheac.fi) reports a pledge change
  shipped in a snapshot before it was in CVS. No fix applies.
  *For PukaraBSD:* policy vocabulary is ABI. The update path has to move
  kernel and userland together or version the vocabulary.
- **unveil bookkeeping raced with process teardown.** [bugs@ 2018-08-25, Gmane 27853](https://marc.info/?i=AM5P189MB04987C6CD6D695C5DCCD4031D9350@AM5P189MB0498.EURP189.PROD.OUTLOOK.COM). A reboot
  hit an unveil assertion while the reaper ran. A later commit moves
  `unveil_destroy()` out of the reaper and says it fixes that race
  ([92e57d7571](https://github.com/openbsd/src/commit/92e57d757126307660d35db02d730fcbf56a2046) (2018-10-04)); it does not cite this report, so the match rests on the
  assertion and the function.

## 3. Kernel interfaces: sizes, indexes and registers from user space

- **semget(2): allocation moved ahead of its check.** [bugs@ 2003-08-20, Gmane 2206](https://marc.info/?i=200308201257.h7KCvfZj084423@mailserver1.hushmail.com), [bugs@ 2003-08-20, Gmane 2210](https://marc.info/?i=200308201523.h7KFNHNd012359@xerxes.courtesan.com).
  A restructuring left the range check on `nsems` after the allocation, so a
  local user could panic the kernel. Fix the same day ([30071632dd](https://github.com/openbsd/src/commit/30071632dd5c8a395661c4759bbffde97d67f596) (2003-08-20)).
- **systrace: syscall number used as an index.** [bugs@ 2002-11-09, Gmane 444](https://marc.info/?i=20021109170605.77344b9d.v1pee@ngs.ru). An invalid syscall
  number under `systrace -A` crashed the system. A range check went in the
  next day ([4e220424d1](https://github.com/openbsd/src/commit/4e220424d12a3359336af215fb4166f571eeba52) (2002-11-10)); the match rests on date and change.
- **sysctl(2): address plus length wrapped.** [bugs@ 2003-11-20, Gmane 3057](https://marc.info/?i=200311200038.41042.sanitized@bigfoot.com), [bugs@ 2003-11-20, Gmane 3063](https://marc.info/?i=Pine.LNX.4.50.0311200915280.9820-100000@alf.ulyssis.org). An old-value
  buffer at the top of the address space panicked the kernel from an
  unprivileged process. `round_page()` overflow is now checked
  ([bebf65abf1](https://github.com/openbsd/src/commit/bebf65abf1cf26456db5c508083842a74e690c60) (2003-11-20), same day; it does not cite the report).
- **/dev/crypto: user size reached a panicking malloc.** [bugs@ 2006-10-25, Gmane 8788](https://marc.info/?i=283f5df10610242159m240624e4lc17e53e1dfbd338@mail.gmail.com). Fixed the
  same day ([af7bd42a1d](https://github.com/openbsd/src/commit/af7bd42a1de3e8f5f62ffb3533b7859f37619e67) (2006-10-25)).
- **getsockopt(2) and setsockopt(2) disagreed on size.** [bugs@ 2005-06-09, Gmane 6121](https://marc.info/?i=200506092049.j59KntgF021163@hades.cis.upenn.edu). The set
  path used an mbuf cluster for large IPsec credentials and the get path did
  not ([75eea9613d](https://github.com/openbsd/src/commit/75eea9613d87eb6c8be9047e9da5404989dd4633) (2005-06-10)).
- **bpf_filter: bounds check written as an addition.** [bugs@ 2014-08-31, Gmane 20926](https://marc.info/?i=7E827296-302F-468B-8499-2B9F7CE79B64@alum.mit.edu).
  `k + sizeof(int32_t) > buflen` wraps on 32-bit platforms and allows an
  out-of-bounds load. Rewritten as a subtraction from the known limit
  ([2a7fff1289](https://github.com/openbsd/src/commit/2a7fff12898c72d742a253f913e54c4b3ccbe524) (2014-09-19)).
- **ptrace(2) could set privileged register bits on PowerPC.** [bugs@ 2007-09-09, Gmane 9988](https://marc.info/?i=20070909091421.B97D590399@mail.m-online.net).
  i386 already filtered them ([87b51b63bd](https://github.com/openbsd/src/commit/87b51b63bd6c9ff9c6ce2d466d08d3a0cc33ac1a) (2007-09-09)).
- **i386 did not handle a trap that amd64 did.** [bugs@ 2009-10-01, Gmane 14461](https://marc.info/?i=806f58f20910011802u5c137e77p5eeb6c4810385d4@mail.gmail.com). Unmasking an SSE
  exception let an unprivileged program panic the kernel
  ([41292c9e26](https://github.com/openbsd/src/commit/41292c9e269c4ad4d8d2aac228f356e6e5fd219d) (2009-10-03)).
- **A tunable wider than the field behind it.** [bugs@ 2017-04-26, Gmane 25088](https://marc.info/?i=CAC%2BtfSD98psOMVYZ%3Dhb_ffMmC%3Di7Puqig40Egg1iK0N8sUhBnw@mail.gmail.com), [bugs@ 2017-04-27, Gmane 25089](https://marc.info/?i=20170427130255.GB27683@t430s.bluhm.invalid).
  `kern.somaxconn` is an `int` and `so_qlimit` a `short`; the sysctl now
  rejects out-of-range values ([7f66a4077b](https://github.com/openbsd/src/commit/7f66a4077be71b605204accda37ba68b91754fdd) (2017-04-27)).
- **Long reads from random(4) starved other processes on SMP.** [bugs@ 2007-09-25, Gmane 10068](https://marc.info/?i=200709250853.l8P8rI5F002728@ijzel.lucifier.net).
  The reporter said a year later that it was still unfixed ([bugs@ 2008-10-05, Gmane 12462](https://marc.info/?i=20081005182959.GC11969@lucifier.net)); it was
  then fixed with `yield()`
  ([e05b37f502](https://github.com/openbsd/src/commit/e05b37f5025e432d317e7022be2804b3e047a2df) (2008-10-15)).

*For PukaraBSD:* these are one class. Every length, count, index and register
value crossing into the kernel needs its check before the first use, written
so it cannot wrap, on every architecture and on the get path as well as the
set path. The syscall fuzzing plan should include top-of-address-space
buffers and maximum counts for each call.

## 4. Lifetime, reference counts and races

- **accept(2) slept between dequeue and soaccept.** [bugs@ 2012-08-14, Gmane 18816](https://marc.info/?i=502A134A.9000709@gmail.com), [bugs@ 2012-10-22, Gmane 19060](https://marc.info/?i=20121021222624.GB1958@t60.bluhm.invalid). A
  TCP reset in the gap tore the socket down and panicked the kernel
  ([5720a504bc](https://github.com/openbsd/src/commit/5720a504bceff4de2b76c2cc37a470c3456b6362) (2012-10-17)).
- **A rewrite dropped a NULL check.** [bugs@ 2016-06-12, Gmane 23673](https://marc.info/?i=20160612095121.GA49948@saturn.2f30.org), [bugs@ 2016-07-05, Gmane 23778](https://marc.info/?i=20160705121457.GE3698@figo.nolizard.org). The rewritten
  UNIX-socket garbage collector panicked under ordinary browser use; the
  check was restored ([fc98e2bdc0](https://github.com/openbsd/src/commit/fc98e2bdc0c653eee0b3e9a76a6d96f190c4eb04) (2016-07-12)).
- **dup2(2) on a half-open descriptor.** [bugs@ 2018-05-21, Gmane 27342](https://marc.info/?i=20180521121319.GA49551@oliva.grenadille.net). A descriptor that
  `accept(2)` had reserved but not finished could be duplicated, and exit
  then panicked. Such descriptors now return `EBUSY`
  ([b0204ad4c4](https://github.com/openbsd/src/commit/b0204ad4c4f1a5f3321a8f25851aaa79e1fd1f89) (2018-05-28)).
- **bpf open was not atomic.** [bugs@ 2007-02-21, Gmane 9284](https://marc.info/?i=45DC73C8.1060206@esentire.com). Two openers could race and leave a
  device busy with no owner ([b93ed4d5d4](https://github.com/openbsd/src/commit/b93ed4d5d4d757a18c22b879de8c731032785d02) (2007-03-04)).
- **A 16-bit reference count.** [bugs@ 2007-07-27, Gmane 9870](https://marc.info/?i=20070727185453.6361.qmail@mail.tako.de), [bugs@ 2007-08-03, Gmane 9890](https://marc.info/?i=200708031842.l73Ig5Is001029@cvs.openbsd.org). The quota structure's
  count could wrap with many active vnodes; widened to 32 bits, with the
  proposed assertion left out ([8178f91367](https://github.com/openbsd/src/commit/8178f913674a9d4294da18d89a6c12e4f6c66726) (2007-08-03)).
- **A free routine that ignored the reference count.** [bugs@ 2015-04-23, Gmane 21801](https://marc.info/?i=201504240238.t3O2cYAb004306@wilbur.25thandClement.com).
  `X509_STORE_free` freed a store still shared with an `SSL_CTX`
  ([36b8750d28](https://github.com/openbsd/src/commit/36b8750d2828526fc94c61ed23c55d3386b63241) (2015-04-25)).
- **An object freed while a library still used it.** [bugs@ 2017-11-20, Gmane 26312](https://marc.info/?i=CA6FDD74-37E1-4F07-96C5-717A980EE0BF@sysdump.net), [bugs@ 2017-11-28, Gmane 26334](https://marc.info/?i=20171128012559.GM19825@diehard.n-r-g.com).
  relayd's TLS inspection crashed on every HTTPS request. The committer took
  the contributed fix minus one line that would have caused a double free
  ([b0d8ea5fba](https://github.com/openbsd/src/commit/b0d8ea5fba5e639422b2b497e0a42f6a8d6a0979) (2017-11-28)).

## 5. Network-facing parsers and daemons

- **ARP: a drop path leaked the packet.** [bugs@ 2003-05-03, Gmane 1512](https://marc.info/?i=C66D5DFF75BF9B4C9B903D0049AA45F1014AE1E3@ignor-exch-2.intra.ignite.se), [bugs@ 2003-05-04, Gmane 1518](https://marc.info/?i=20030504115639.GI21928@insomnia.benzedrine.cx). Anyone on the
  LAN could exhaust mbuf clusters ([6c7f164c63](https://github.com/openbsd/src/commit/6c7f164c6351b16aaf4f664f1e82ab1c8c11a715) (2003-05-04)).
- **IPv6: path MTU learned from ICMP was not clamped.** [bugs@ 2004-02-10, Gmane 3556](https://marc.info/?i=00f701c3ef7f%24bda7c640%245002790a@angarsk.yukos.ru), [bugs@ 2004-02-09, Gmane 3557](https://marc.info/?i=20040209191303.5f4fcdd2@leela.theapt.org).
  Remote kernel crash, already fixed when the advisory reached the list
  ([a86627188f](https://github.com/openbsd/src/commit/a86627188fa4bd52dec7229ba3f06a1da340b9f4) (2004-02-04)).
- **tcpdump L2TP dissector.** [bugs@ 2003-12-20, Gmane 3268](https://marc.info/?i=20031220154225.B20FA12721@komnata.komnata.pl), [bugs@ 2003-12-21, Gmane 3276](https://marc.info/?i=200312212335.hBLNZ258032135@cvs.openbsd.org). One UDP packet crashed it;
  the first patch was incomplete ([518644c6b3](https://github.com/openbsd/src/commit/518644c6b368585da900f2b77ed06c11ae311239) (2003-12-22)).
- **pppd: a length check disabled with `#if 0`.** [bugs@ 2004-10-28, Gmane 4911](https://marc.info/?i=17-1389282112.20041028103317@texnika.com.ua). Fix matched by
  file, week and the cited advisory ([9aa2113bc5](https://github.com/openbsd/src/commit/9aa2113bc546d57847288a4277133421bb6226f1) (2004-11-03)).
- **pf: fragment timeout restarted by every fragment.** [bugs@ 2013-08-12, Gmane 19930](https://marc.info/?i=201308121438.r7CEcCwt006872@eton.blue.cert.org),
  [bugs@ 2013-08-12, Gmane 19931](https://marc.info/?i=20130812210111.GA19306@t60.bluhm.invalid). Fixed in `-current`, with no announcement or backport because it
  was not judged serious ([4697a20621](https://github.com/openbsd/src/commit/4697a2062197126e131347eaaf675e64406a4dde) (2013-07-23)).
- **DTLS: replayed handshake records.** [bugs@ 2014-10-22, Gmane 21113](https://marc.info/?i=5A16C6E2-2B1B-4415-AC49-EB35E34E7564@iki.fi). NULL dereference in a
  listening server ([bb69e32a1b](https://github.com/openbsd/src/commit/bb69e32a1b07094cd9835b477885b495ba6354d7) (2014-10-22)).
- **vmd: validated length, then copied `sizeof`.** [bugs@ 2017-04-21, Gmane 25079](https://marc.info/?i=20170421090557.GA10930@schutijser.com), [bugs@ 2017-04-21, Gmane 25081](https://marc.info/?i=20170421094025.GB56177@kunshan.atexit.net).
  DHCP traffic from a guest overflowed a heap buffer in the host's vmd.
  Malloc canaries caught it within days of the feature landing
  ([bfa31a59c0](https://github.com/openbsd/src/commit/bfa31a59c05c262ffe944cda8d7125b1b0f0b0c7) (2017-04-24)).
- **mountd died of SIGPIPE.** [bugs@ 2018-04-28, Gmane 27209](https://marc.info/?i=20180428070012.GI58570@clue.drijf.net), [bugs@ 2018-04-28, Gmane 27212](https://marc.info/?i=alpine.BSO.2.21.1804281037070.40558@morgaine.local). One client resetting its
  connection took the daemon down ([d350cff270](https://github.com/openbsd/src/commit/d350cff270c8b82f300c5eb6706fae20fac0e6a6) (2018-04-28); the commit does not cite
  the thread).
- **Three-valued results tested as booleans.** [bugs@ 2011-08-26, Gmane 17667](https://marc.info/?i=13E61BCA7787794E89BDF39B8DE40C02458C2968A8@ioaexchange.ioactive.local): iked treated the
  `-1` error from `EVP_VerifyFinal()` as success, which could bypass
  signature verification ([80ff32dd05](https://github.com/openbsd/src/commit/80ff32dd058e251472283ceb618c7b202548120c) (2011-08-27)). [bugs@ 2007-09-25, Gmane 10070](https://marc.info/?i=20070925182706.GA13951@esper.dempsky.org): the same shape in
  ssh's `dh_pub_is_valid()`, judged unreachable by its reporter
  ([389638a625](https://github.com/openbsd/src/commit/389638a625f311587f674e836dbd76eb5f52c233) (2007-09-27)).
- **isakmpd: library call dropped leading zeros.** [bugs@ 2011-05-26, Gmane 17263](https://marc.info/?i=20110526061319.GA31461@localhost.localdomain). After the
  Diffie-Hellman code moved to library calls, peers sometimes derived
  different keys ([390e060ef2](https://github.com/openbsd/src/commit/390e060ef27318997e700f15c0ed877b79ccc8f9) (2011-06-15)).

*For PukaraBSD:* parsers for guest, peer and LAN input belong in the fuzzing
plan before they ship, including error and drop paths. Functions that return
"valid" must not have an error value that reads as true.

## 6. Privilege checks and information disclosure

- **sudo: login class without a named user.** [bugs@ 2013-12-07, Gmane 20195](https://marc.info/?i=18020510986655347579.enqueue@pote.my.domain), [bugs@ 2013-12-07, Gmane 20197](https://marc.info/?i=201312071454.rB7Esp5k002952@core.courtesan.com). The
  check looked at which options were given, so `-g group -c class` let a user
  take any login class's resource limits ([4af631752f](https://github.com/openbsd/src/commit/4af631752f86c5839714d0c0e0dcbf4ec735f350) (2013-12-07)).
  *For PukaraBSD:* authorise on the resulting identity, not on the shape of
  the request.
- **lpd: inode number parsed through an `int`.** [bugs@ 2017-09-20, Gmane 25999](https://marc.info/?i=MEXSPR00MB102F999EFCB436C61EB9A39E1610@MEXSPR00MB102.ausprd01.prod.outlook.com), [bugs@ 2017-09-19, Gmane 26000](https://marc.info/?i=alpine.BSO.2.21.1709192044540.37367@corwin.local). The
  truncation weakened the check that a symlinked print file had not been
  swapped ([0a7f810856](https://github.com/openbsd/src/commit/0a7f810856cbfbb2117cdb2ef66974a8d764c50e) (2017-09-20)).
- **Other users' file offsets were visible.** [bugs@ 2006-05-10, Gmane 7924](https://marc.info/?i=200605101129.k4ABTSvH025472@neptune.solarsail.org), [bugs@ 2006-05-31, Gmane 8062](https://marc.info/?i=200605312345.k4VNj1jG021529@cvs.openbsd.org). The first
  patch scrubbed the data by writing through a user-space pointer and was
  rejected;
  a reworked version went in two years later ([b749a86c2c](https://github.com/openbsd/src/commit/b749a86c2c9c57899ad4dc70bc2b945cd701fb86) (2008-10-07)).
- **A secure option that did not work.** [bugs@ 2016-03-26, Gmane 23187](https://marc.info/?i=ntyjiwasnuhtjyefyruy@jptp), [bugs@ 2016-06-21, Gmane 23719](https://marc.info/?i=yydgykgwntwrthqjhwbh@rppc). relayd would
  not start a relay with a CA file configured, so the working configuration
  had no certificate check. No reply in the mirror and no fix found.

## 7. Userland memory errors

- **getcwd(3)** heap off-by-one, present "since the net.2 days": [bugs@ 2005-01-04, Gmane 5276](https://marc.info/?i=41DA516D.5050205@scan-plus.de),
  [c1303ccb8c](https://github.com/openbsd/src/commit/c1303ccb8cbab2809c6e4eb45dab8ea8773cb8b5) (2005-01-05).
- **ident(1)** unchecked copy into a stack buffer, in newly written
  replacement code: [bugs@ 2006-04-30, Gmane 7848](https://marc.info/?i=200604301858.k3UIwQUI030660@petunia.outback.escape.de), [8958bb4a5b](https://github.com/openbsd/src/commit/8958bb4a5bb9461cad689ca1f79940080e901cb1) (2006-05-01).
- **vfprintf(3)** out-of-bounds read: [bugs@ 2004-09-24, Gmane 4744](https://marc.info/?i=200409242058.i8OKwpsj022947@zardoc.esmtp.org). The first commit dropped a
  line continuation and needed a follow-up titled "oops"
  ([b738aef1cc](https://github.com/openbsd/src/commit/b738aef1ccd0620e729c0bd7a3c2fa6a7a91b317) (2004-09-24), [df26cb7147](https://github.com/openbsd/src/commit/df26cb714794b5b37cf85f9666e84dee3f9cc2fc) (2004-09-25)).
- **scandir(3)** sized its array from `st_size`: [bugs@ 2007-06-13, Gmane 9739](https://marc.info/?i=20070614031945.GA28301@panix.com). The first patch
  used `MIN` where `MAX` was meant; the reporter caught it
  ([57f92aee30](https://github.com/openbsd/src/commit/57f92aee30215dd5a0f1b8c6304daafd65a90ac2) (2007-06-26)).
- **tail(1)**: a leak fix introduced a double free: [bugs@ 2008-05-30, Gmane 11179](https://marc.info/?i=d791b8790805300933p26976742t8945a8ea1faa893b@mail.gmail.com),
  [88365b4636](https://github.com/openbsd/src/commit/88365b46367dfdcd86d6f27c6e3ddbfbe098a8dc) (2008-06-02).
- **openssl ocsp**: one variable held owned and borrowed memory:
  [bugs@ 2017-11-29, Gmane 26347](https://marc.info/?i=27ec3e3b03715b2abf3598cbdd8f0309.squirrel@mail.kagu-tsuchi.com), [bugs@ 2017-11-29, Gmane 26349](https://marc.info/?i=alpine.BSO.2.21.1711291539320.12470@corwin.local), [3588fced5a](https://github.com/openbsd/src/commit/3588fced5a2392ba5266b68a0d3552bbb34a6564) (2017-11-29).
- **fmt(1)** NUL written one byte past a heap buffer, found by fuzzing:
  [bugs@ 2018-10-17, Gmane 28130](https://marc.info/?i=20181017142017.GU64774@pestilenz.org), [bugs@ 2018-10-17, Gmane 28131](https://marc.info/?i=20181017164729.GK91363@clue.drijf.net), [c0cf38245a](https://github.com/openbsd/src/commit/c0cf38245a67f5252cbc7e0201952e8ab32772ea) (2018-10-18).

Three of these (tail, ocsp, fmt) and the vmd case in section 5 were reported
because malloc's own checks aborted the program.
*For PukaraBSD:* keep the allocator's checks on in test builds and run the
base tools under a fuzzer with them enabled.

## 8. How reports were handled

- **Embargoed reports sent to the public list.** [bugs@ 2005-12-05, Gmane 7133](https://marc.info/?i=Pine.BSO.4.63.0512050957000.29977@fonzo.intra.drijf.net), [bugs@ 2005-12-06, Gmane 7144](https://marc.info/?i=4395B720.1050806@redteam-pentesting.de) (2005)
  and [bugs@ 2017-09-19, Gmane 26000](https://marc.info/?i=alpine.BSO.2.21.1709192044540.37367@corwin.local) (2017). In both, a researcher mailed `bugs@` and a developer
  pointed out that it is public.
  *For PukaraBSD:* the security contact must be the easiest address to find,
  and the public bug channel should say so where reports are filed.
- **A precise source-level report with no reply.** [bugs@ 2008-11-05, Gmane 12807](https://marc.info/?i=OFF8AFEA68.0D105C8D-ONC12574F8.006DB9FE-C12574F8.00757B5D@lancom.de) named two wrong
  length calculations in isakmpd. The fix came 14 months later and says the
  buffer "might overflow" ([4c29762457](https://github.com/openbsd/src/commit/4c2976245703021b8b8a8e331447aa398d9be320) (2010-01-10)); it does not credit the report.
- **A remote crash closed with no root cause.** [bugs@ 2005-05-21, Gmane 6008](https://marc.info/?i=200505211521.j4LFL4FD032608@midian.online.ptt.ru), [bugs@ 2005-08-03, Gmane 6368](https://marc.info/?i=200508031559.j73FxVRw028971@cvs.openbsd.org). The PR
  was closed because the submitter said `-current` no longer crashed.
- **Friction over what counts.** [bugs@ 2003-08-20, Gmane 2213](https://marc.info/?i=200308201817.h7KIHShd027300@cvs.openbsd.org) answers the semget report with
  "It's a crash."
- **Wrong reports cost time.** 19 of the 142 threads were invalid: a scanner
  alarm, a misread index, effects that need root first. Three examples:
  [bugs@ 2005-04-20, Gmane 5879](https://marc.info/?i=ff8b243705041917521d7fac7a@mail.gmail.com), [bugs@ 2017-01-17, Gmane 24669](https://marc.info/?i=20170117141327.GF72712@local), [bugs@ 2018-10-16, Gmane 28141](https://marc.info/?i=20181016161244.34427865@zencurity.com).

## Suggestions for the plans (none decided)

1. Plan 04: no path-based exceptions in cell policy; a peer-caused violation
   fails the operation and does not kill the receiver; kernel-internal file
   access is exempt and marked.
2. Plan 03: one review rule for every value crossing into the kernel, with
   wrap-proof comparisons, and fuzz cases at the top of the address space.
3. Plan 15 or 23: treat policy vocabulary as ABI across updates.
4. Plan 22: round-trip tests for tools that rewrite system databases under
   the sandbox; fuzz guest-facing and LAN-facing parsers; allocator checks on
   in test builds.
5. Plan 24: require a root-cause statement and regression test for lifetime
   fixes, whoever wrote them; make the private contact
   prominent on the public channel; record the fix commit when closing.

## Not covered

- `bugs@` after October 2018, and 412 marked threads before it.
- All of `tech@`, `misc@` and `source-changes@`.
- `announce@` errata notices from 2020 to 2025 (about 150), and the 2026
  notices for X, expat, network daemons and drivers. Release announcements
  for OpenSSH, LibreSSL, OpenBGPD, OpenSMTPD and rpki-client (about 240) were
  not read.
- The errata patch files. The errata pages of every release are on disk (see
  the handoff), but only the entries cited above were read.
