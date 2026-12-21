# OpenBSD bugs@, second pass: 2018 to 2026, and older threads left unread

The [first pass](openbsd-list-mirror-findings.md) read 142 cases from a mirror
of bugs@ that stopped in October 2018. The mirror is now complete to 15
December 2026. This pass reads the new eight years and goes back for the older
threads the first pass marked but did not read. The [errata
history](openbsd-errata-history.md) is the companion to it. Nothing here is a
design decision; those are in the [plans index](../plans/README.md).

## Scope and method

- **Source.** The local, git-ignored `mail-archive/` mirror of
  `gmane.os.openbsd.bugs`, articles 1 to 42278 (39,241 files, August 2002 to
  15 December 2026), fetched over NNTP. `tech@` was still downloading when
  this was written and is not covered.
- **New range.** 14,131 articles from October 2018 on, in 3,748 threads. The
  same keyword filter as the first pass (42 patterns) marked 426 threads. 192
  of them were read, as 171 cases: replies that lost their thread headers were
  merged with the thread they belong to. The other 234 marked threads and
  every unmarked thread were not read.
- **Older range.** The first pass read 184 of the 554 threads it had marked,
  as 142 cases. This pass read the other 370, as 334 cases. No marked thread
  from before October 2018 is left unread.
- **Verdicts.** New range: 56 security, 84 robustness with no attacker
  shown, 23 wrong or rejected, 8 not about security. Older range: 35
  security, 121 robustness, 33 wrong or rejected, 145 not about security.
  The older threads were chosen by keyword alone, which is why so many were
  not about security.
- **Checking.** Reader agents quoted 1,301 body lines. A script compared each
  quote with the cited line of the mirrored message: four were off by one line
  and one was attributed to the wrong article; none of those five is used
  below. Every cited commit was looked up in the full-history `openbsd-src/`
  clone. For each case below the reader's summary, the quoted lines and the
  commit subject were then read again.
- **Audit of 2026-12-18.** Every case in sections 1 to 9 was checked a second
  time against the messages and commits, by readers who had not written it and
  were asked to find errors. Each objection was looked up before anything was
  changed. About thirty statements were corrected; most were too strong,
  several were wrong. A later reader should still open the linked message
  before relying on a detail.
- **Limits of "no fix found".** It means a search of the named files in the
  clone found nothing, not that no fix exists. The clone ends on
  2026-11-30, so for reports from November 2026 it says little. The ports
  and X11 trees are not in the clone.
- **Links.** Message links are marc.info's permanent links, found by looking
  up each mirrored Message-ID on marc.info on 2026-12-15. Messages from 2002
  and 2003 cannot be looked up that way and were found through marc.info's
  month listings and matched on date and body text: eight of the messages
  linked here. On 2026-12-18 every linked page was fetched and compared with
  the mirrored message in text, sender and time. Two of the eight had pointed
  at a reply that quotes the message; both are corrected. One message, sent on
  2026-12-15, was still not on marc.info on 2026-12-18 and is cited by its
  mirror number only. The Gmane number beside each link locates the message in
  the mirror.
- **Names.** Developers are named where a reply or a commit is theirs.
  People who only reported a bug are not named.

## 1. pledge and unveil after the rollout

The first pass covered 2015 to 2018, when programs were being converted.
These are the years after.

### The kernel rule was wrong

- **A sibling error code was missed** ([bugs@ 2018-10-26, Gmane 28225](https://marc.info/?l=openbsd-bugs&m=154055846131610), 2018). `unveil` of a path on
  a read-only filesystem failed with `EROFS`, which broke a program when
  `/etc` was mounted read-only. The reporter sent a diff the same day. Nobody
  else answered. Another developer reported the same thing seven months later
  ([bugs@ 2019-06-08, Gmane 29339](https://marc.info/?l=openbsd-bugs&m=155999955818708)) and it was fixed then: [fefc7cd01b](https://github.com/openbsd/src/commit/fefc7cd01b6620ed9427a760df667436f645e230) (2019-07-18).
- **Two vnode reference leaks** ([bugs@ 2019-07-16, Gmane 29517](https://marc.info/?l=openbsd-bugs&m=156327869513248), [bugs@ 2019-07-31, Gmane 29592](https://marc.info/?l=openbsd-bugs&m=156459064430255), 2019). A program
  that called `unveil` inside a chroot, or on ".", left the filesystem
  impossible to unmount. Both came from a shortcut for "the parent is the
  same vnode". Fixes: [5198a29ea8](https://github.com/openbsd/src/commit/5198a29ea88ecaea009af5e75dfac1fa539b7c95) (2019-08-01), [bc4b169111](https://github.com/openbsd/src/commit/bc4b169111bdea5dc3c4679b4505cb5cd9c78597) (2019-08-04).
- **`openat` relative to a directory descriptor** ([bugs@ 2019-08-06, Gmane 29626](https://marc.info/?l=openbsd-bugs&m=156512303426846), 2019) failed
  after `unveil` when the lookup did not pass an unveiled vnode. First
  explained as how the mechanism works, then fixed: [93c275fdf7](https://github.com/openbsd/src/commit/93c275fdf7ea81adb5e3feb9c3945525dc488caa) (2019-09-11).
- **An implied directory hid its own parent's rule** ([bugs@ 2021-12-01, Gmane 34307](https://marc.info/?l=openbsd-bugs&m=163836449716984), 2021).
  With `/` unveiled for reading and one file under `/usr/bin` unveiled for
  execution, `stat("/usr/bin")` failed. The node the kernel creates for the
  directory carried no permissions and was read as a refusal. Fix:
  [2abaea44e7](https://github.com/openbsd/src/commit/2abaea44e751d3c2558b628869322dd0ce33b3eb) (2022-01-09), which marks nodes the program set itself.
- **Mount points** ([bugs@ 2024-02-19, Gmane 37760](https://marc.info/?l=openbsd-bugs&m=170833464414866), February 2024). After `unveil("/", "r")` a
  relative open under a filesystem mounted over another directory failed,
  while the absolute path worked; a tester saw the reverse case, files staying
  reachable. A developer suspected a cached vnode. The fix came two years
  later: [d1d2d0149e](https://github.com/openbsd/src/commit/d1d2d0149e8d1bcbf850c86c17b6f28a14b8b4a7) (2026-03-13), for a mount point on a mount point, "Found by naddy
  by mounting an mfs /usr/obj on /usr/obj", which is the reporter and the
  set-up of this thread. No errata entry names it. A fix ten days earlier, for
  paths that start with ".." at a mount point, is [b85dd4aff9](https://github.com/openbsd/src/commit/b85dd4aff9bc3043b3d37b030387f5ece8c2c5b9) (2026-03-03), issued as
  [erratum 7.7/025](https://www.openbsd.org/errata77.html#p025_unveil_mount)
  and is a different defect.

### The program's list was wrong

- **A missing path made a check pass** ([bugs@ 2020-08-07, Gmane 31738](https://marc.info/?l=openbsd-bugs&m=159680067418797), 2020). su(1) did not
  unveil `/etc/nologin`. The file was then invisible to su, so the check
  that refuses logins while it exists could not see it. Fix:
  [a8dc0ba10d](https://github.com/openbsd/src/commit/a8dc0ba10d20a4e9a0011aa745717e6916159398) (2020-08-17). A hidden file looks the same as an absent one; a check
  that treats absence as permission fails open.
- **An input the configuration allows, but the promises do not**
  ([bugs@ 2021-03-02, Gmane 32914](https://marc.info/?l=openbsd-bugs&m=161471824018111), 2021). relayd was killed at start because its private key was
  encrypted and it tried to open the terminal to ask for the passphrase. No
  fix was found. The user also posted part of the key to the list and was
  told to replace it.
- **A path only taken when an interface appears** ([bugs@ 2026-08-21, Gmane 41588](https://marc.info/?l=openbsd-bugs&m=178732796964516), 2026). The
  link-layer discovery daemon was killed whenever an interface was created.
  The fix changed both sides: the program's promises ([c3dc09b3cd](https://github.com/openbsd/src/commit/c3dc09b3cd294ba2b56be87960e6b69bee21bf20) (2026-08-23)) and
  the kernel's list of what "route" allows ([5785518fb3](https://github.com/openbsd/src/commit/5785518fb3727f65e5731b0f19e78493cf80a718) (2026-08-23)).
- **Older cases of the same kind**: inetd lost the right to remove its own
  socket at exit ([bugs@ 2017-10-03, Gmane 26036](https://marc.info/?l=openbsd-bugs&m=150707656507794), 2017; [942ef79866](https://github.com/openbsd/src/commit/942ef7986633d61d9e952513f7c1a612d81675e2) (2017-10-04)); `openssl s_time` could
  not resolve a host name ([bugs@ 2017-11-01, Gmane 26221](https://marc.info/?l=openbsd-bugs&m=150958127706251), 2017; [ebcad5986c](https://github.com/openbsd/src/commit/ebcad5986c9b36a7af7adde2dcbd39333e8dde97) (2017-11-02)). Both were one
  missing promise, found by users, not by tests.

### The feature was removed instead of the promise widened

- **World-writable mail spools** ([bugs@ 2020-05-25, Gmane 31302](https://marc.info/?l=openbsd-bugs&m=159043985815321), 2020). A helper took a
  different path there and was killed. A developer proposed two more
  promises; the fix removed support for such spools: [da07b1a330](https://github.com/openbsd/src/commit/da07b1a33098c80ae09a68169c20a6485e5f3453) (2020-05-27).
- **A library doing name lookups for a paste** ([bugs@ 2020-01-07, Gmane 30481](https://marc.info/?l=openbsd-bugs&m=157842725819911), 2020). A
  terminal was killed when another program asked for the host name through
  the selection mechanism. Developers called the library code misguided and
  said they were removing it. The X11 tree is not in the clone, so the
  change was not checked.
- **An option nobody could use** ([bugs@ 2026-04-21, Gmane 41127](https://marc.info/?l=openbsd-bugs&m=177679732622548), 2026). `rdate -c` opened a
  zone file its promises did not allow. A diff to add the promise was
  refused with "Fail closed"; the option was removed: [4cfc5daa56](https://github.com/openbsd/src/commit/4cfc5daa560e34e8850a816837410ed1b53c0fea) (2026-04-28).

### A change somewhere else broke a pledged program

- **A library default** ([bugs@ 2025-11-22, Gmane 40281](https://marc.info/?l=openbsd-bugs&m=176381651015140), 2025). A login-setup call began creating
  a per-user runtime directory by default. calendar(1), run from the daily
  job, was killed for it. The developers judged the library default the
  mistake and made it opt-in: [1f2e215df0](https://github.com/openbsd/src/commit/1f2e215df07e49fd2b255cb29e825e5ca61c2cd0) (2025-11-24).
- **A binary patch that left a program out** ([bugs@ 2026-03-07, Gmane 40811](https://marc.info/?l=openbsd-bugs&m=177288979206525), March 2026). The
  kernel erratum that removed the "tmppath" promise went out without the
  rebuilt calendar(1). The old binary asked for a promise the patched
  kernel refused. Alexander Bluhm confirmed it for two releases and several
  architectures: "calendar fix is in errata patch and cvs -stable, but not
  in syspatch" ([bugs@ 2026-03-07, Gmane 40818](https://marc.info/?l=openbsd-bugs&m=177292267019874)). A second report four days later ([bugs@ 2026-03-11, Gmane 40848](https://marc.info/?l=openbsd-bugs&m=177325427032613))
  found the rebuilt program could not send mail, because a kernel rule
  change had stopped permitting `/dev/null` implicitly: [a40e44c682](https://github.com/openbsd/src/commit/a40e44c6827aaf0fdd43dce38f0034961eff65fc) (2026-03-16).
  The errata side of this is in the
  [errata history](openbsd-errata-history.md), section 8.

### The expectation was wrong

- **`kill(0, sig)` under any promise** ([bugs@ 2026-05-13, Gmane 41179](https://marc.info/?l=openbsd-bugs&m=177867560024350), 2026) was reported as a
  sandbox weakness. Theo de Raadt answered that it is intended and required.
  Seven weeks later one sentence was added to the manual, in a commit that
  answers the same belief but does not name this report: [8d1b8f783b](https://github.com/openbsd/src/commit/8d1b8f783b45a1d03c92e96da5237e2f4f31ecde) (2026-06-30).
- **Promises carried across exec** ([bugs@ 2020-03-08, Gmane 30785](https://marc.info/?l=openbsd-bugs&m=158377814510981), 2020). A program that
  unveiled only itself and then re-executed was killed, since the dynamic
  loader was not unveiled. The answer from the author of the interface was
  not to use that feature.

## 2. Lifetime, reference counts and races in the kernel

- **Reference counting removed as redundant, then put back** ([bugs@ 2019-07-31, Gmane 29593](https://marc.info/?l=openbsd-bugs&m=156459314831128),
  2019). A fault in a bpf(4) detach path after a virtual machine shut down was
  suspected to come from a commit that had removed descriptor reference
  counting; another developer answered that the cause was not understood yet.
  Eleven weeks later a similar panic, found by the public fuzzer syzkaller,
  was explained, and the counting was put back: [ab6f3f1658](https://github.com/openbsd/src/commit/ab6f3f1658d987621dbca8137c4b8adcfecb3014) (2019-10-21).
- **An ordinary program crashed the kernel through kqueue** ([bugs@ 2019-12-30, Gmane 30446](https://marc.info/?l=openbsd-bugs&m=157773709829462),
  2019). A multithreaded network program run as a normal user tripped an
  assertion on a multi-processor machine. No reply; the reporter pointed at
  concurrent work, probably [f30ff743e5](https://github.com/openbsd/src/commit/f30ff743e52846729253f7d022fbb7df256009f6) (2019-12-31). That match rests on date and
  subject alone.
- **A deferred task outlived its owner** ([bugs@ 2022-06-17, Gmane 35295](https://marc.info/?l=openbsd-bugs&m=165547229911089), 2022). A pending task
  kept a kqueue alive past the table of descriptors it belonged to. Fix:
  [dc399801d5](https://github.com/openbsd/src/commit/dc399801d5c5a8186948b30d54856b4091647d85) (2022-06-27).
- **Registrations left behind when a device detached** ([bugs@ 2023-06-16, Gmane 36699](https://marc.info/?l=openbsd-bugs&m=168690563132530), 2023). A
  panic in `poll` when a USB sound card was switched on. Fix: [dc2df9f71c](https://github.com/openbsd/src/commit/dc2df9f71c3caaa89801d5a855853875ddbebf18) (2023-07-06),
  which clears the registrations when the event queue is torn down.
- **A buffer freed and then sent** ([bugs@ 2020-10-30, Gmane 32201](https://marc.info/?l=openbsd-bugs&m=160408271016992), 2020). A change began
  honouring a "drop" answer from the packet-capture hook by freeing the
  packet, without stopping the code that transmits it. It panicked
  fail-over pairs running a DHCP server. Found by a user bisecting kernels.
  Fix: [8cc342303f](https://github.com/openbsd/src/commit/8cc342303f91667c147f040fa665ccf3f912c9cd) (2021-01-04), issued as
  [erratum 6.8/012](https://www.openbsd.org/errata68.html#p012_carp),
  labelled a reliability fix.
- **A case a comment had warned about** ([bugs@ 2021-05-04, Gmane 33208](https://marc.info/?l=openbsd-bugs&m=162011934428198), 2021). A rewrite of a
  firewall state link to use atomic operations took one reference too few when
  both ends were the same object. One machine hit an assertion; the developer
  read another machine's fault as a use after free. Fix: [83714fa12a](https://github.com/openbsd/src/commit/83714fa12aa34703bf2fcc5e2d25f7f8a463dae7) (2021-05-17).
- **Fifteen months to find** ([bugs@ 2020-09-16, Gmane 31943](https://marc.info/?l=openbsd-bugs&m=160028886617841), 2020). A wireless access point
  panicked on an unset key. A first commit did not stop it. The cause,
  found in December 2021 ([bugs@ 2021-12-03, Gmane 34314](https://marc.info/?l=openbsd-bugs&m=163856843326160)), was that frames queued for a station
  were purged from one queue but not another when the station went away;
  without the key check it would have been a use after free. Fix:
  [a6224a8bfd](https://github.com/openbsd/src/commit/a6224a8bfd916580a78c4412ad835884a962e158) (2021-12-07).
- **The crash site was the victim** ([bugs@ 2022-08-23, Gmane 35516](https://marc.info/?l=openbsd-bugs&m=166124228103568), 2022). A fault in address
  expiry showed a freed-memory pattern. Reference counting was hardened
  ([18a4466927](https://github.com/openbsd/src/commit/18a44669273a480c6bde7a39e70e368af32c272f) (2022-08-29)), and the crash was back within a week, and again on the
  release that followed. A developer later blamed a virtual network driver. No
  fix for the driver was found.
- **Not fixed in the mirror's window**: a use after free of a process
  structure in the reaper under bursts of short-lived children
  ([bugs@ 2026-10-09, Gmane 41845](https://marc.info/?l=openbsd-bugs&m=179160089758021), October 2026; no reply).
- **Fixed on the main branch, stable branches asked about** ([bugs@ 2026-11-17, Gmane 42151](https://marc.info/?l=openbsd-bugs&m=179495109686014),
  November 2026). A map entry was read after the lock that protects it was
  dropped for I/O. The public fuzzer syzbot found it with a memory checker.
  Fix: [c98cf00bb4](https://github.com/openbsd/src/commit/c98cf00bb445e20021842cac31ae59c621dc356f) (2026-11-22). The reporter's follow-up of 2026-12-15 in the same
  thread (Gmane 42274; not on marc.info by 2026-12-18, so it has no link) says
  a normal user can trigger it and that the two supported releases still carry
  the old code. There is no reply in the mirror, and the 8.0 errata page as
  fetched on 2026-12-15 has no entry that names this function.

Older threads, same class:

- **Process filters in kqueue, 2002** ([bugs@ 2002-10-01, Gmane 143](https://marc.info/?l=openbsd-bugs&m=103346555423220)). A notification was posted
  on a process that had exited and whose record had been returned to the
  pool. Fixed the same day: [f085e6239e](https://github.com/openbsd/src/commit/f085e6239e866bec2b12d0f07311ec9ecec4dcc7) (2002-10-01), completed by [2748598367](https://github.com/openbsd/src/commit/2748598367ea41d5571005bdc211e8395a7ce13a) (2002-10-01).
- **Every core dump leaked kernel memory** ([bugs@ 2010-09-17, Gmane 16034](https://marc.info/?l=openbsd-bugs&m=128472512904815), 2010). Any user could
  exhaust kernel memory with a program that faults in a loop. Fixed the same
  day: [dc5410f197](https://github.com/openbsd/src/commit/dc5410f197fa2c1b78ce35843ed2424fd10937e3) (2010-09-17).
- **A driver that worked because of a use after free** ([bugs@ 2017-03-15, Gmane 24927](https://marc.info/?l=openbsd-bugs&m=148957536120214), 2017).
  A correct change to USB transfer handling froze a touchpad whose driver
  depended on reading freed memory. With a release near, the correct change
  was reverted: [894037fa45](https://github.com/openbsd/src/commit/894037fa45025e09333d3f3b2523bd8412c20189) (2017-03-17).

## 3. Kernel input checks: sizes, padding and what a device says

- **Padding bytes copied to user space** ([bugs@ 2021-12-15, Gmane 34382](https://marc.info/?l=openbsd-bugs&m=163958613129241), [bugs@ 2021-12-15, Gmane 34383](https://marc.info/?l=openbsd-bugs&m=163958613329243), 2021). Two
  reports from Trend Micro's Zero Day Initiative: structures built on the
  stack and copied out through `sysctl` without being cleared. Fixed the
  same day for both address families: [1823cafe65](https://github.com/openbsd/src/commit/1823cafe65caf80f9a4cb5fb7a691e021b9f1232) (2021-12-15); issued as
  [erratum 7.0/008](https://www.openbsd.org/errata70.html#p008_mrt). The
  reports were sent in full to the public list.
- **The same class again in 2026** ([bugs@ 2026-05-13, Gmane 41178](https://marc.info/?l=openbsd-bugs&m=177866420515298)). Four bytes of kernel stack
  in a trace record. Fixed the same day: [7ef9c5a333](https://github.com/openbsd/src/commit/7ef9c5a33359f897d13394fda5a0c700f97920c4) (2026-05-13).
- **An address used before it was validated** ([bugs@ 2026-11-08, Gmane 42088](https://marc.info/?l=openbsd-bugs&m=179417731287504), November 2026).
  A route request's gateway is read as a link-layer address before its type
  and length are checked; six bytes from past the allocation go out in an
  ARP packet. Root is needed. No fix by the end of the clone.
- **An inverted test that stayed two years** ([bugs@ 2019-02-18, Gmane 28797](https://marc.info/?l=openbsd-bugs&m=155048248404602), 2019). A range
  check on the kernel-memory device used "and" where "or" was meant, so it
  never fired. Developers agreed with the posted fix. It was committed in
  March 2021: [fc24682d16](https://github.com/openbsd/src/commit/fc24682d162d1168f8409889883aa738fd923555) (2021-03-24).
- **A device is input too** ([bugs@ 2025-05-23, Gmane 39572](https://marc.info/?l=openbsd-bugs&m=174804330209902), [bugs@ 2025-05-25, Gmane 39575](https://marc.info/?l=openbsd-bugs&m=174816898027805), [bugs@ 2025-05-25, Gmane 39576](https://marc.info/?l=openbsd-bugs&m=174816993928121), 2025). Three
  bugs in a USB mobile-broadband driver, forwarded from FreeBSD's tracker:
  lengths and offsets the device supplies were added and used without checks.
  The fixes, in the order of the reports: [bd1b66ffeb](https://github.com/openbsd/src/commit/bd1b66ffebcda0453ad9f606516a5d20b14bbe6e) (2025-05-26) (a network prefix
  length), [ea2a3e6e59](https://github.com/openbsd/src/commit/ea2a3e6e59dfb51eb08f76e8df69e0b2358c91b1) (2025-06-05) (an offset plus a length that wrapped) and
  [a3912f8462](https://github.com/openbsd/src/commit/a3912f8462f6ae021ae1541619b56ce82a3c4697) (2025-06-10) (offsets in a transfer header).
- **Three bugs in one mail, one forgotten** ([bugs@ 2024-09-02, Gmane 38616](https://marc.info/?l=openbsd-bugs&m=172526381014854), 2024). An NFS report
  listed three remote crashes, two in the server and one in the client. Two
  were fixed within ten days. The third was fixed eight months later, after
  the same person reported it again ([bugs@ 2025-04-28, Gmane 39444](https://marc.info/?l=openbsd-bugs&m=174590348105113)): [16e894ce34](https://github.com/openbsd/src/commit/16e894ce34f4b836ef0ee0694f698e62dc62321c) (2025-04-30).
- **A comparison done by subtraction** ([bugs@ 2026-04-10, Gmane 41037](https://marc.info/?l=openbsd-bugs&m=177580691027238), 2026). Fragment
  identifiers were compared by subtracting them into a signed integer. It
  had been wrong since the field was widened in 2011. IPv6 fragments with
  far-apart identifiers were dropped, and a sender controls the identifier.
  Fix: [747740863c](https://github.com/openbsd/src/commit/747740863ce9e6890008c88b7d0ac4946fcf2d67) (2026-04-12).
- **A copied error path** ([bugs@ 2026-04-10, Gmane 41038](https://marc.info/?l=openbsd-bugs&m=177581051129471), 2026). New firewall code undid the
  wrong operation on the wrong tree when a name was duplicated, leaving a
  freed entry linked. The code was five months old. Fix: [32063577ec](https://github.com/openbsd/src/commit/32063577ec63b5b2c70aa310279d5c1768294678) (2026-04-12).
- **A missing free that a normal user could reach** ([bugs@ 2026-11-05, Gmane 42021](https://marc.info/?l=openbsd-bugs&m=179388163264415), November
  2026). One error return in raw IPv4 output leaked the packet. The
  reporter says `ping`, which is set-user-ID, reaches it for any user.
  Fixed the same day: [179e83b3e1](https://github.com/openbsd/src/commit/179e83b3e1b99618ae5d29456b1b21b8a9e1a65b) (2026-11-05).

Older threads, same class:

- **An interface name copied as an Ethernet address** ([bugs@ 2015-03-10, Gmane 21610](https://marc.info/?l=openbsd-bugs&m=142597465619921), 2015).
  A route added with a link-level destination put a name longer than six
  bytes into the frame header on the stack. Fix: [dbae7f73c4](https://github.com/openbsd/src/commit/dbae7f73c45744c0104590f666679f2a2a5cd7ba) (2015-03-14), then
  [1fcea1a594](https://github.com/openbsd/src/commit/1fcea1a594926ea1767eded56f56845917d60444) (2015-03-18) in the userland tool.
- **A partition map with more entries than the label has slots**
  ([bugs@ 2008-08-06, Gmane 11605](https://marc.info/?l=openbsd-bugs&m=121804889025142), 2008). Fix: [ade0baa163](https://github.com/openbsd/src/commit/ade0baa163d6133e4fe8026609911d585f4f983e) (2008-08-24).
- **A hardware-crypto fallback that never allocated its key schedule**
  ([bugs@ 2013-10-18, Gmane 20045](https://marc.info/?l=openbsd-bugs&m=138215647813350), 2013). A remote VPN client triggered kernel heap corruption
  on one CPU family. Fix: [0113927ba0](https://github.com/openbsd/src/commit/0113927ba0d81e287033bbe442c4193bcfb3ae3f) (2013-10-29).

## 4. Hypervisor and guest

- **A guest crashed the host** ([bugs@ 2021-05-07, Gmane 33258](https://marc.info/?l=openbsd-bugs&m=162041132917179), 2021). Heavy disk I/O in a guest
  caused a protection fault in the host kernel on AMD processors. The host
  state for the physical CPU was reloaded on a "resume" flag that did not
  mean "same CPU". An earlier report of it had not been reproduced. Fix:
  [97ad4f7f93](https://github.com/openbsd/src/commit/97ad4f7f93830151ea04ac20ee6bfaaea2593cb4) (2021-05-11).
- **A less trusted backend can panic a guest** ([bugs@ 2026-11-25, Gmane 42198](https://marc.info/?l=openbsd-bugs&m=179585605219492), November 2026). In
  the Xen network front end the admission check and the assertion behind it
  disagree by one, and ignore fragment counts. A backend that falls behind
  makes the guest panic. The reporter states an AI assistant helped find and
  analyse it. No reply and no fix by the end of the clone. The same assertion
  had already stopped a production firewall in December 2025 ([bugs@ 2025-12-17, Gmane 40412](https://marc.info/?l=openbsd-bugs&m=176598196916386)); a
  diff for it was posted that day, got two approvals in May 2026 ([bugs@ 2026-05-03, Gmane 41164](https://marc.info/?l=openbsd-bugs&m=177781245028951)
  and replies) and is not in the clone. The same reporter's [bugs@ 2026-11-25, Gmane 42199](https://marc.info/?l=openbsd-bugs&m=179585607019498) says 8.0
  cannot boot as one kind of Xen guest because drivers assume legacy PC
  hardware is present.
- **An erratum that broke guests, and the answer** ([bugs@ 2018-07-31, Gmane 27708](https://marc.info/?l=openbsd-bugs&m=153306582008562), 2018).
  After the erratum for a speculation fix, 6.3 rebooted at once under
  KVM on some AMD hosts. Asked for a corrected erratum, Theo de Raadt
  replied "We consider it a bug in KVM" ([bugs@ 2018-08-07, Gmane 27760](https://marc.info/?l=openbsd-bugs&m=153367006103388)). The main branch got a
  workaround: [0aed8ed9bb](https://github.com/openbsd/src/commit/0aed8ed9bbd3b447d0cf5654b8a331c0affce43d) (2018-08-01).

## 5. Network daemons and packet parsers

### Mail

- **A listener's TLS context freed with a session** ([bugs@ 2021-03-30, Gmane 33068](https://marc.info/?l=openbsd-bugs&m=161709554631417), 2021).
  Found from a production crash. The probable fix, by date and code path:
  [3eeb45c460](https://github.com/openbsd/src/commit/3eeb45c460c786be9126bb08e8eb46c6ba0de13b) (2021-04-05).
- **A user's forward file crashed the delivery child** ([bugs@ 2023-03-18, Gmane 36343](https://marc.info/?l=openbsd-bugs&m=167914842806073), 2023).
  An expansion token that is empty outside one context was passed to a
  string copy. Fix: [1750b24852](https://github.com/openbsd/src/commit/1750b2485245729867353d98b376ca12415da42b) (2023-03-19).
- **Two out-of-bounds reads found by fuzzing** ([bugs@ 2026-03-27, Gmane 40912](https://marc.info/?l=openbsd-bugs&m=177462471517213), 2026):
  [76af690f2b](https://github.com/openbsd/src/commit/76af690f2be5ba36cf32394d85670c5b36bf8964) (2026-04-01), [9532dfe990](https://github.com/openbsd/src/commit/9532dfe99015c9731e8bd3c76c781a67e6533b36) (2026-04-01).

### Routing and address daemons

- **A fix that added an overflow** ([bugs@ 2026-05-18, Gmane 41226](https://marc.info/?l=openbsd-bugs&m=177914117375493), 2026). A bounds check
  added to the SNMP daemon rounded a length up, and the rounding wrapped.
  It never reached a release. Replaced three days after the report:
  [19a7e1efad](https://github.com/openbsd/src/commit/19a7e1efad25879f5ad1c86ba620fdaa33ac7d15) (2026-05-21), whose message begins "Implement a better fix."
- **A prefix length from the wire used as a loop bound** ([bugs@ 2026-05-18, Gmane 41227](https://marc.info/?l=openbsd-bugs&m=177914117475494),
  2026): one packet, before any neighbour is accepted, writes past a
  16-byte address on the stack. Fixed eleven weeks later: [38556f9d88](https://github.com/openbsd/src/commit/38556f9d88df4854f048afb0c11bd3147ec2e92a) (2026-08-06).
  The commit does not name the report.
- **Added where it should subtract** ([bugs@ 2026-05-18, Gmane 41228](https://marc.info/?l=openbsd-bugs&m=177914119075501), 2026): [8d24b512b3](https://github.com/openbsd/src/commit/8d24b512b3e3e3789edbecbd89489af662c47a71) (2026-05-19),
  the next day.
- **Bytes compared with items** ([bugs@ 2026-05-21, Gmane 41261](https://marc.info/?l=openbsd-bugs&m=177940294847667), 2026). A log loop in the DHCP
  client read past an eight-entry array, in verbose mode only. Fix, three
  months later: [a536f3ad07](https://github.com/openbsd/src/commit/a536f3ad07397caac6e29caaede6ad3c264a2262) (2026-08-14).
- **A helper copied from the kernel that exits on bad input**
  ([bugs@ 2026-05-21, Gmane 41262](https://marc.info/?l=openbsd-bugs&m=177940300047702), 2026). One router advertisement with a prefix length over 128
  killed the address-configuration daemon on every machine on the link. A
  developer answered that it had already been reported; fix the next day:
  [9fe2e278d0](https://github.com/openbsd/src/commit/9fe2e278d03a79df5558a249c947078a093257d9) (2026-05-22).
- **Not fixed in the mirror's window**: a read past the end of a routing
  message buffer in the BGP daemon ([bugs@ 2025-07-04, Gmane 39727](https://marc.info/?l=openbsd-bugs&m=175167062717891), 2025; no reply, no commit to
  that file through 2025).
- **Older**: an out-of-bounds read that killed BGP sessions on receipt of
  a bad path attribute ([bugs@ 2018-09-18, Gmane 27973](https://marc.info/?l=openbsd-bugs&m=153730999628940), 2018; [51491708bc](https://github.com/openbsd/src/commit/51491708bc8d00833c10032fdf9c61bedb3022ea) (2018-09-20),
  [d04df93831](https://github.com/openbsd/src/commit/d04df93831fe37af372e74dda5413ce59c0edfb0) (2018-09-20)).

### Certificate validation, HTTP

- **A validator that follows a redirect with no target** ([bugs@ 2026-04-08, Gmane 41015](https://marc.info/?l=openbsd-bugs&m=177570864231662),
  2026): a server could crash the fetch process. Fix: [f97bb3898e](https://github.com/openbsd/src/commit/f97bb3898e4d5eef036c382a0c37dcd75c914318) (2026-04-09).
- **The wrong one of two similar pointers** ([bugs@ 2026-04-08, Gmane 41016](https://marc.info/?l=openbsd-bugs&m=177570865531676), 2026): an overlap
  check compared element zero of an array instead of the current element,
  which the reporter says let a deny rule be bypassed. Committed as sent:
  [566debf87d](https://github.com/openbsd/src/commit/566debf87d661c2ed816de66da56b8d23eb76465) (2026-04-09).
- **A lenient request parser** ([bugs@ 2026-04-13, Gmane 41065](https://marc.info/?l=openbsd-bugs&m=177608740308616), 2026). The web server recognised
  one transfer encoding exactly and otherwise fell back to the length header,
  so it could disagree with a proxy in front of it about where a request ends.
  A developer judged the impact small and the strictness worth having, and
  posted a diff that refused unknown values. It was not committed. A later
  commit, which credits another reporter, refuses only requests that carry
  both "chunked" and a length: [fc4fdcb5aa](https://github.com/openbsd/src/commit/fc4fdcb5aaf06167ea60293ff1f8791b7ed9b0c8) (2026-06-03).

### Packet printers

- **A zero-length element that never advanced the loop** ([bugs@ 2020-10-24, Gmane 32129](https://marc.info/?l=openbsd-bugs&m=160353015911574),
  2020), first seen as a packet received from the Internet. Fix:
  [9d41c16906](https://github.com/openbsd/src/commit/9d41c16906b279ed9301276a66fe6b416bc36526) (2020-10-26).
- **Unsigned lengths that wrap** ([bugs@ 2023-02-20, Gmane 36218](https://marc.info/?l=openbsd-bugs&m=167690049412254), 2023). Found by reading the
  code, then turned into a packet that crashed the printer. Fix:
  [2b7cc9f7bd](https://github.com/openbsd/src/commit/2b7cc9f7bdbb904bcb6bd8f480378653a3842200) (2023-02-28), and [9fd53d3a18](https://github.com/openbsd/src/commit/9fd53d3a184b4b9a66557587baff934243fa4451) (2023-03-13) for a sibling. The same idiom in a
  third protocol ([bugs@ 2023-03-04, Gmane 36296](https://marc.info/?l=openbsd-bugs&m=167793382201339)) had no reply and no commit.
- **Wire strings printed raw** ([bugs@ 2023-02-23, Gmane 36242](https://marc.info/?l=openbsd-bugs&m=167717498527438), 2023). A crafted packet changed
  the operator's terminal colours. Theo de Raadt said it should escape
  them as another printer already does. No commit was found.
- **Older**: unbounded recursion in a tunnel printer, already public when
  reported ([bugs@ 2003-12-24, Gmane 3291](https://marc.info/?l=openbsd-bugs&m=107226880015596), 2003; [518644c6b3](https://github.com/openbsd/src/commit/518644c6b368585da900f2b77ed06c11ae311239) (2003-12-22)).

### Key exchange and remote login

- **An error read as success** ([bugs@ 2011-08-26, Gmane 17666](https://marc.info/?l=openbsd-bugs&m=131435177207230), 2011). The IKEv2 daemon tested
  a verification result with "not", and the library returns minus one on
  error. An error counted as a valid signature. Fixed the next day:
  [80ff32dd05](https://github.com/openbsd/src/commit/80ff32dd058e251472283ceb618c7b202548120c) (2011-08-27).
- **Two crashes in the older key-exchange daemon that were never fixed in
  the mirror**: a null dereference after an unsupported identity type
  ([bugs@ 2008-06-25, Gmane 11378](https://marc.info/?l=openbsd-bugs&m=121440623129208), 2008; no reply), and a use of freed memory closed after
  months with "Feedback timeout" (the report: [bugs@ 2006-10-24, Gmane 8785](https://marc.info/?l=openbsd-bugs&m=116174316803035), 2006; the closing mail with those words: bugs@ 2007-02-24, Gmane 9322, read in the local mirror).
- **A counter incremented twice** ([bugs@ 2018-06-25, Gmane 27517](https://marc.info/?l=openbsd-bugs&m=152996304529934), 2018). After a conversion to
  a different line-reading call, the SSH server miscounted the primes in
  its group file and fell back to a fixed group. Any client asking for
  group exchange triggered the warning. Fix: [04d6f81fd5](https://github.com/openbsd/src/commit/04d6f81fd5888033b973d0bd2c39a09f65b52608) (2018-06-26).
- **A client crash with a public exploit and no answer** ([bugs@ 2021-09-03, Gmane 33785](https://marc.info/?l=openbsd-bugs&m=163066376305469), 2021). A
  maintainer of another telnet implementation reported that a public script
  crashes OpenBSD's client too, with a patch. No reply in the mirror, and only
  an indentation change to the file since.

### Packet filter

- **A fix committed and reverted within a day** ([bugs@ 2023-08-28, Gmane 36972](https://marc.info/?l=openbsd-bugs&m=169323553021966), 2023).
  Unsolicited ICMP error packets left through a translating rule without
  translation and without state, which shows internal addresses.
  Alexandr Nedvedicky reproduced it ([bugs@ 2023-09-03, Gmane 37010](https://marc.info/?l=openbsd-bugs&m=169370706714252)) and committed a fix:
  [3705290718](https://github.com/openbsd/src/commit/37052907186eaecdbf43aa8a0eb182df97f7146f) (2023-09-07). It broke IPv6 neighbour discovery and was reverted the
  next day: [dbfb0ac19d](https://github.com/openbsd/src/commit/dbfb0ac19d839cc872d4bdbb1244cafedad802ea) (2023-09-08). The reader found no later attempt through
  2024.

## 6. Userland memory errors

### The 2026 fuzzing series

Seventeen reports between 27 March and 1 April 2026 came from one person. All
but one name a coverage-guided fuzzer (AFL++), and seven mention an
undefined-behaviour checker. The reporter later became a committer and
committed several of the fixes.

- **A stack buffer overflow in the C library** ([bugs@ 2026-04-01, Gmane 40932](https://marc.info/?l=openbsd-bugs&m=177503763932358)): a capability
  record name longer than 1,024 bytes was copied into a fixed buffer. Fix:
  [5323d24150](https://github.com/openbsd/src/commit/5323d241502e0ec0fb9dc955f98b6fc1fac150c1) (2026-04-17).
- **A lookup table too short for all byte values** ([bugs@ 2026-03-31, Gmane 40924](https://marc.info/?l=openbsd-bugs&m=177495398321022)):
  [7c6b5cdc9f](https://github.com/openbsd/src/commit/7c6b5cdc9fb20964d5580b3b181a39780e20b97e) (2026-04-01).
- **The crash was not the bug the patch fixed** ([bugs@ 2026-03-31, Gmane 40925](https://marc.info/?l=openbsd-bugs&m=177496356928834)). Todd Miller
  showed that the reporter's test case reached a different defect than the one
  the patch addressed, and fixed both: [cb64dfb359](https://github.com/openbsd/src/commit/cb64dfb359da7ae10f72792d84b0dd129174b284) (2026-04-02).
- **A fix that broke a large build** ([bugs@ 2026-03-31, Gmane 40928](https://marc.info/?l=openbsd-bugs&m=177496500230052)). The first commit capped a
  repetition count at 255. A documentation tool in the ports tree uses
  1,000. It was reverted two days later and replaced by a check for
  negative values only: [51e8ce08d8](https://github.com/openbsd/src/commit/51e8ce08d8c9170691b06c97f8c1fde26d73520c) (2026-05-26).
- **The filesystem checker crashes on what it is meant to check**
  ([bugs@ 2026-04-01, Gmane 40934](https://marc.info/?l=openbsd-bugs&m=177505019010407)): an offset read from disk is used without a range check. No
  reply, no fix.

### Other cases

- **A length still counted in bytes after a move to UTF-8** ([bugs@ 2023-10-27, Gmane 37185](https://marc.info/?l=openbsd-bugs&m=169850299112675), 2023):
  an out-of-bounds write in awk's substring function, found by a user's small
  test case and a developer's memory checker in a day. Fix: [1ba75be16d](https://github.com/openbsd/src/commit/1ba75be16dd230788bd7e15f8304ec0b071c3ce1) (2023-10-28).
- **A size parameter that was never used** ([bugs@ 2021-01-14, Gmane 32657](https://marc.info/?l=openbsd-bugs&m=161063509203509), 2021): a buffer
  overflow in a libc address parser, found by another project's regression
  tests. Fix: [73159aebc3](https://github.com/openbsd/src/commit/73159aebc3abfb2b38a6bde8cc4c693d93b287f9) (2021-01-19).
- **Fuzzer findings in a tool nobody answered for** ([bugs@ 2020-02-17, Gmane 30709](https://marc.info/?l=openbsd-bugs&m=158193146710424), 2020): several
  memory errors in the tags generator; no developer replied and nothing was
  committed. An earlier small fix for the same tool was approved on the list
  ([bugs@ 2019-11-03, Gmane 30135](https://marc.info/?l=openbsd-bugs&m=157293688112494), 2019) and never committed.
- **Two swapped size arguments** ([bugs@ 2026-11-17, Gmane 42147](https://marc.info/?l=openbsd-bugs&m=179487584084127), November 2026) in a wide
  character stream function; no fix by the end of the clone.

Older threads:

- **A fix that left the overflow in place** ([bugs@ 2003-02-06, Gmane 979](https://marc.info/?l=openbsd-bugs&m=104463535913172), 2003). A user showed
  that the fix for a buffer overflow in a print-queue tool still overflowed
  with two long arguments. The loops were rewritten: [b43aae5a29](https://github.com/openbsd/src/commit/b43aae5a29bd9cf9e791bc064e2e59505911333d) (2003-02-13).
- **The stack protector's early catch** ([bugs@ 2003-02-20, Gmane 1059](https://marc.info/?l=openbsd-bugs&m=104576305823602), 2003). An unbounded
  loop ran past an array on one architecture and was caught by the new
  stack protector; on another it had only worked by luck. Fix:
  [52ca2ceb02](https://github.com/openbsd/src/commit/52ca2ceb02056458e422bea7219858111b20beae) (2003-02-28).
- **Zeroing more than was allocated** ([bugs@ 2005-11-07, Gmane 6966](https://marc.info/?l=openbsd-bugs&m=113138683701309), 2005): [0134059233](https://github.com/openbsd/src/commit/0134059233579d7f3e948a4cf60b0f41afa72fe4) (2005-11-10).
- **Two pointers to one allocation, both freed** ([bugs@ 2007-04-13, Gmane 9532](https://marc.info/?l=openbsd-bugs&m=117661792706559), 2007):
  [328a3381a8](https://github.com/openbsd/src/commit/328a3381a868a977d1233c477743aae1cd15ac02) (2007-04-16).
- **A null pointer after a failed allocation** ([bugs@ 2008-02-18, Gmane 10681](https://marc.info/?l=openbsd-bugs&m=120333182214893), 2008):
  [ae541f995c](https://github.com/openbsd/src/commit/ae541f995cd61ce145c416fdd93dc8c2f75b0970) (2008-02-23).
- **The sort tool**: a write past a key buffer, closed a year later with a
  different fix ([bugs@ 2010-01-21, Gmane 14929](https://marc.info/?l=openbsd-bugs&m=126413229024203), 2010; [ad9c7e0498](https://github.com/openbsd/src/commit/ad9c7e049865a7aaa240c828bb249b0b0a0a527f) (2011-01-01)); an input-driven crash on a
  large file with a workaround and no fix ([bugs@ 2013-01-21, Gmane 19305](https://marc.info/?l=openbsd-bugs&m=135879734616538), 2013; the tool was
  replaced by FreeBSD's in 2015, [79428148d6](https://github.com/openbsd/src/commit/79428148d6760015526a1d5ac4b2b1714963edc5) (2015-03-17)).
- **After an advisory** ([bugs@ 2003-09-17, Gmane 2469](https://marc.info/?l=openbsd-bugs&m=106381378820034), 2003): further buffer-allocation fixes
  from another distribution's audit were merged within days:
  [c1b7707a37](https://github.com/openbsd/src/commit/c1b7707a37d94d7a47af366e06a98ab6098659b5) (2003-09-18).

## 7. Privilege and secrets

- **Holding root longer than needed** ([bugs@ 2002-09-04, Gmane 291](https://marc.info/?l=openbsd-bugs&m=103670192113984), 2002). A patch narrowed
  the windows in which the FTP daemon regains root and forbade switching
  user inside a session. Accepted: [98ee8727ac](https://github.com/openbsd/src/commit/98ee8727ac7253d5a804f195db56c9e74e9f8ac5) (2002-11-15).
- **Third-party software built as whoever types make** ([bugs@ 2002-08-24, Gmane 306](https://marc.info/?l=openbsd-bugs&m=103670280315228), 2002). The
  report cites the trojaned configure scripts of OpenSSH, irssi and others and
  proposes building as an unprivileged user. The entry was closed in 2003 with
  a note that the submitter was working on a new version.
- **Signal handlers installed after the work began** ([bugs@ 2007-02-24, Gmane 9320](https://marc.info/?l=openbsd-bugs&m=117232599428983), 2007). A
  gateway login shell changed filter rules before it could handle a
  termination signal. Fixed nineteen months later, after a general request to
  retest old entries ([bugs@ 2008-10-02, Gmane 12162](https://marc.info/?l=openbsd-bugs&m=122300165211267)): [1be1eb5cb3](https://github.com/openbsd/src/commit/1be1eb5cb303ba66dd68bf5aca909f170c6bf506) (2008-10-07).
- **Keys on the command line** ([bugs@ 2020-10-01, Gmane 32011](https://marc.info/?l=openbsd-bugs&m=160160546525919), 2020). Wireless and tunnel keys
  given to the interface configuration tool are visible to other local
  users in the process list. No reply and no change found.
- **Crash dumps hold secrets** ([bugs@ 2017-01-13, Gmane 24635](https://marc.info/?l=openbsd-bugs&m=148431370318187), 2017). A user reporting a panic put
  the kernel core on a public web server ([bugs@ 2017-01-13, Gmane 24638](https://marc.info/?l=openbsd-bugs&m=148434403028525)). Sebastien Marie: "I
  strongly discourage publishing bsd.0.core files publicly", and to assume the
  host leaked its secrets ([bugs@ 2017-01-14, Gmane 24641](https://marc.info/?l=openbsd-bugs&m=148438782303653)).

## 8. Filesystem images as input

The same exchange three times in thirteen years.

- **2013** ([bugs@ 2013-07-17, Gmane 19833](https://marc.info/?l=openbsd-bugs&m=137404874320805)). A fuzzed ext2 image panicked the kernel. A
  developer: the code "panics when it encounters a broken filesystem. That
  is by design." ([bugs@ 2013-07-20, Gmane 19853](https://marc.info/?l=openbsd-bugs&m=137434747911672))
- **2020** ([bugs@ 2020-02-27, Gmane 30741](https://marc.info/?l=openbsd-bugs&m=158277859812685)). A fuzzed FFS image tripped an assertion. Theo de
  Raadt: "Garbage in, garbage out." ([bugs@ 2020-02-26, Gmane 30742](https://marc.info/?l=openbsd-bugs&m=158277890112749)) Neither the filesystem
  code nor the checker can identify all damage.
- **2026** ([bugs@ 2026-04-01, Gmane 40934](https://marc.info/?l=openbsd-bugs&m=177505019010407), above). The checker itself crashes on a corrupted
  image. The reporter argues it processes untrusted media such as USB
  sticks. No reply.

The project's position is stable: mounting an image means trusting it.

## 9. How reports were handled

### Slow, or lost

- A local hang any user can cause, by reading a very large sparse file
  ([bugs@ 2025-10-22, Gmane 40080](https://marc.info/?l=openbsd-bugs&m=176115999228858), October 2025). Other users reproduced it for a year; one
  wrote that it persists in 8.0 ([bugs@ 2026-11-05, Gmane 42030](https://marc.info/?l=openbsd-bugs&m=179392041909504)). No developer reply in the
  mirror and no fix found.
- Correct diffs that waited: nine months (section 1, read-only filesystems),
  two years (section 3, the inverted test).
- A padding fix for the WireGuard driver that one developer called "good
  as-is" and nobody committed; the reporter wrote eleven weeks later that it
  was "stuck in limbo" ([bugs@ 2026-10-22, Gmane 41922](https://marc.info/?l=openbsd-bugs&m=179270822773772); first report [bugs@ 2026-08-07, Gmane 41544](https://marc.info/?l=openbsd-bugs&m=178610582493242)).
- An entry for a local denial of service that stayed open about four years
  until a developer could no longer reproduce it ([bugs@ 2003-06-03, Gmane 1660](https://marc.info/?l=openbsd-bugs&m=105463614203452), 2003).

### Getting a fix to people running a release

- **"syspatch is not planned"** ([bugs@ 2022-11-21, Gmane 35880](https://marc.info/?l=openbsd-bugs&m=166902635014735), [bugs@ 2022-11-21, Gmane 35881](https://marc.info/?l=openbsd-bugs&m=166902901416736), 2022). A firewall
  pair on the stable branch panicked every few days. The fix was already
  on the main branch ([5f17b30aee](https://github.com/openbsd/src/commit/5f17b30aee8b388e13101395f1f026cb3b5be4a6) (2022-11-08)); the operator asked for a binary
  patch and was told none was planned.
- **A fix that did not become an erratum** ([bugs@ 2018-01-20, Gmane 26604](https://marc.info/?l=openbsd-bugs&m=151646250212164), 2018). A kernel
  stack overrun from a routing loop was fixed on the main branch
  ([c0a69b8ad4](https://github.com/openbsd/src/commit/c0a69b8ad4bcb9d884249062cf1e23117af1224b) (2017-10-19)) and backported by hand for the reporter, who asked why
  it was not among that month's errata ([bugs@ 2018-02-03, Gmane 26681](https://marc.info/?l=openbsd-bugs&m=151765365415092)). No answer in the
  mirror.
- The 2026 use after free in section 2, and the guest-breaking erratum in
  section 4, are the same question.

### The list is public

- The two Zero Day Initiative reports in section 3 arrived on the public
  list with full detail.
- In 2026 two reports, a stack over-read in verbose mode and a crash from one
  packet on the local link, ended with "No public disclosure planned until
  you've had time to fix." Both had been sent to bugs@. Stuart Henderson:
  "That was a public disclosure." ([bugs@ 2026-05-21, Gmane 41263](https://marc.info/?l=openbsd-bugs&m=177940321147792))

### Tool-generated and AI-assisted reports, 2026

- **A linting tool, four reports, two valid** ([bugs@ 2026-04-08, Gmane 41014](https://marc.info/?l=openbsd-bugs&m=177570862431638)). One developer
  asked whether AI was being used; another thanked the reporter and asked
  for shorter reports, noting such generated reports arrive daily
  ([bugs@ 2026-04-10, Gmane 41036](https://marc.info/?l=openbsd-bugs&m=177579911023460)). The two valid ones are in section 5 and were fixed the next
  day.
- **A belief about the manual**, reported more than once, led to a
  documentation commit whose message begins "Yet another AI assisted report"
  (section 1, `kill`).
- **An AI-written diff for a real bug.** In a second thread on the WireGuard
  padding bug ([bugs@ 2026-09-13, Gmane 41653](https://marc.info/?l=openbsd-bugs&m=178935440057111)) the reporter said an AI coding tool had written the
  first diff, untested ([bugs@ 2026-09-18, Gmane 41687](https://marc.info/?l=openbsd-bugs&m=178978102263398)); a later one was partly written by hand.
  The thread turned to the use of AI, and the bug stayed unfixed in the
  mirror.
- **Disclosed AI assistance, no reply**: the two Xen reports in section 4.
- **One reporter, 35 subjects in six days** (43 messages with some sent twice,
  3 to 8 November 2026; 17 cases were read), on network pseudo-interfaces:
  reference leaks, missing loop checks, lock-order inversions. Several name a
  purpose-built fuzzer. Eleven commits that credit the reporter are in the
  clone, among them [5e4d47788b](https://github.com/openbsd/src/commit/5e4d47788bd38b3e59380fd9adbc3cc785f949cb) (2026-11-07), [d808092a51](https://github.com/openbsd/src/commit/d808092a517fb50677f4d6343fe7d7b378764241) (2026-11-07) and the raw IPv4 fix in
  section 3; the clone ends three weeks after the reports. Examples:
  [bugs@ 2026-11-04, Gmane 41978](https://marc.info/?l=openbsd-bugs&m=179375322328277), [bugs@ 2026-11-04, Gmane 41979](https://marc.info/?l=openbsd-bugs&m=179375457529052), [bugs@ 2026-11-08, Gmane 42072](https://marc.info/?l=openbsd-bugs&m=179411168653443).

### Reports that were wrong, and said so

- A reporter withdrew a buffer-termination finding after their own proof of
  concept failed; another withdrew a null-pointer report on finding the bug
  was only in a ported copy. Both are among the 23 wrong or rejected threads
  and are not linked here.

## Suggestions for the plans (none decided)

These are observations for whoever writes the plans. None is a decision.

1. **A hidden file must not read as an absent file.** The su case: when a
   confinement list hides a path that a security check consults, the check
   passes. Any policy for agents that hides paths needs each consumer to
   tell "not there" from "not visible", or needs the check done before
   confinement.
2. **Test every path a configuration can reach under confinement.** Most
   program-side failures here were options, shutdown paths or rare events
   (a new interface, an encrypted key, a world-writable directory). They
   were found by users in production.
3. **Prefer removing a feature to widening a grant**, as OpenBSD did twice in
   section 1 and said it would do a third time.
4. **Treat the confinement kernel code as young code.** Kernel bugs in unveil
   were reported in 2018, 2019, 2021 and 2024, and two mount-point fixes
   followed in 2026. Paths that cross mount points, relative lookups and
   implied parent directories were each wrong once.
5. **A changed default in a shared library is a change to every confined
   program that calls it.**
6. **Ship kernel and userland changes that depend on each other as one
   tested unit** (the calendar chain).
7. **Clear every structure copied out of the kernel, by rule.** The same class
   of leak was fixed in 2021 and again in 2026.
8. **Treat devices, hypervisor backends and guests as senders of input.**
   Sections 3 and 4.
9. **Do not expect upstream to harden against hostile disk images.** A
   system that mounts media from outside has to isolate that step itself.
10. **Plan for fixes that never reach a release branch.** Several kernel
    fixes here stayed on the main branch. A derived system needs its own
    way to pick them up.
11. **Expect a high volume of machine-found reports upstream**, of mixed
    quality, and upstream attention spread thin: several 2025 and 2026
    reports with reproducers had no reply.
12. **Keep keys off command lines and treat crash dumps as secret.**

## Not covered

- 234 marked threads from 2018 to 2026, and all unmarked threads. The keyword
  filter misses reports that describe a security problem in other words.
- `misc@` and the commit list, except the commit notices cited in the errata
  history. `tech@` has [its own document](openbsd-tech-list-pass.md).
- Fixes in the ports and X11 trees, and fixes after 2026-11-30.
- Whether "no reply in the mirror" means no reply at all: developers also
  answer off-list, and Gmane's copy can miss messages.
- Severity. No entry here was reproduced; impact statements are the
  reporter's or the developer's.
