# OpenBSD errata, releases 2.0 to 8.0: counts, classes and matched commits

This reads every errata page OpenBSD has published and counts what is on
them. It adds to the [list mirror findings](openbsd-list-mirror-findings.md),
which cover the errata of 7.8 to 8.0 in detail, and to the
[second pass over bugs@](openbsd-bugs-list-second-pass.md). Nothing here is a
design decision; those are in the [plans index](../plans/README.md).

## Scope and method

- **Source.** The 61 pages `errata20.html` to `errata80.html` in the
  `openbsd/www` mirror at commit
  [`a57cd7d`](https://github.com/openbsd/www/tree/a57cd7d7c6911c87f67a9c2683df81d67d3d6cc4),
  fetched on 2026-12-15. The entry links below go to the live pages on
  `www.openbsd.org`; all anchors used here were found in the mirrored pages on
  2026-12-18, and on the live site for 7.8 only.
- **Parsing.** A script split the pages into 1574 entries. An erratum that
  applies to two or three supported releases appears on each page, so entries
  were also counted once per date and text: 979 distinct entries,
  870 of them dated. The undated ones are all of releases 2.0 to 2.4
  and six of 2.5 (1996 to 1999), whose pages give no dates. The number of
  distinct entries depends a little on how duplicates are found: three other
  ways gave 95, 96 and 102 for 2026 instead of 98.
- **Labels.** "Labelled security" and "labelled reliability" are the
  project's own words on each entry (`SECURITY FIX`, `RELIABILITY FIX`).
  They are reported as written, not judged.
- **Component and class.** A keyword classifier placed each entry in a
  component (kernel, imported code such as X11, Perl or BIND, OpenBSD's own
  userland, its TLS library) and in zero or more defect classes. This is the
  weak part. Two hand-checked samples of 50 security entries each found the
  component wrong in 5 and 8 entries, and the class wrong or missing in 9 and
  6. Rules were corrected after each sample. A third sample of 60 entries,
  drawn on 2026-12-18 with the final rules, had the component wrong in 6 (a
  seventh is debatable) and the class wrong or missing in 6. Those misplaced
  entries and one found beside them were then set right by hand; the rules
  were left alone. Read every component and class count below as approximate,
  with about one entry in ten wrong. Four of the seven entries set right were
  kernel errata counted elsewhere, so the kernel counts are more likely too
  low than too high.
- **Commits.** For 21 errata from 2016 to 2025 a reader agent searched the
  full-history `openbsd-src/` clone for the change on the main branch. Each
  hash was then looked up again and its message compared with the erratum.
  "Cites" means the commit message describes the same defect; "by change"
  means it was matched on date and files alone. The clone has no stable
  branches, so the erratum's own commit is not in it. Two matches were
  confirmed through the commit notices on marc.info, where the stable-branch
  notice names the erratum file.
- **Patch files.** On 2026-12-20 the maintainer allowed fetching them from
  `ftp.openbsd.org`, whose robots file refuses automated access: 60 requests
  for one archive per release, three seconds apart. Section 9 compares them
  with the main branch.

## 1. How many, and how they were labelled

| Releases | Entries | Labelled security | Labelled reliability | Other label | Kernel | Imported code | Own userland | Own TLS library | Not placed |
|---|---|---|---|---|---|---|---|---|---|
| 2.0 to 2.9 | 244 | 124 | 45 | 75 | 83 | 47 | 82 | 0 | 32 |
| 3.0 to 3.9 | 250 | 172 | 73 | 5 | 77 | 106 | 58 | 0 | 9 |
| 4.0 to 4.9 | 129 | 56 | 70 | 3 | 52 | 45 | 23 | 0 | 9 |
| 5.0 to 5.9 | 187 | 85 | 99 | 3 | 58 | 53 | 46 | 14 | 16 |
| 6.0 to 6.9 | 352 | 197 | 153 | 2 | 167 | 55 | 75 | 25 | 30 |
| 7.0 to 7.9 | 377 | 235 | 142 | 0 | 122 | 118 | 100 | 17 | 20 |
| 8.0 | 35 | 22 | 13 | 0 | 24 | 8 | 2 | 1 | 0 |

- A recount on 2026-12-21 of the labels the 2.0 to 2.9 pages print did not reproduce 124 (one reading gave 118); how this row was counted is not recorded.
- An entry is counted on every release page it appears on, so the totals are
  larger than the number of distinct defects.
- Releases 4.9 to 5.2 (2011 and 2012) have 1, 2, 1 and 5 entries. The pages
  give no reason. The mirrored announce@ list also has nothing from 2011.
- The share placed in imported code is highest for 3.x (about four in ten)
  and lowest for 6.x (about one in six). It is about three in ten for 7.x.

## 2. Distinct entries per year

| Year | Distinct entries | of them kernel |
|---|---|---|
| 1999 | 22 | 8 |
| 2000 | 60 | 18 |
| 2001 | 38 | 10 |
| 2002 | 32 | 11 |
| 2003 | 29 | 9 |
| 2004 | 37 | 12 |
| 2005 | 15 | 6 |
| 2006 | 26 | 6 |
| 2007 | 20 | 11 |
| 2008 | 17 | 8 |
| 2009 | 15 | 5 |
| 2010 | 18 | 10 |
| 2011 | 6 | 2 |
| 2012 | 2 | 0 |
| 2013 | 13 | 5 |
| 2014 | 27 | 6 |
| 2015 | 30 | 6 |
| 2016 | 40 | 18 |
| 2017 | 42 | 28 |
| 2018 | 38 | 22 |
| 2019 | 38 | 19 |
| 2020 | 46 | 16 |
| 2021 | 35 | 11 |
| 2022 | 35 | 9 |
| 2023 | 40 | 9 |
| 2024 | 19 | 3 |
| 2025 | 32 | 7 |
| 2026 | 98 | 48 |

- 2026 has 98 distinct entries up to 15 December. Among the dated entries no
  earlier year has more than 60; the undated ones, from 1996 to 1999, are not
  in this table. About half of the 2026 entries are in the kernel.
- Within 2026 the count rises through the year: 16 entries in September, 10
  in October, 20 in November and 11 in the first half of December.
- The errata text does not say how a defect was found. The
  [second pass over bugs@](openbsd-bugs-list-second-pass.md) has the 2026
  reports that state a fuzzer or an AI tool found the bug, and the
  [mailing-list lessons](openbsd-mailing-list-lessons.md) have the
  semaphore erratum whose CVE record cites an AI vendor.

## 3. Kernel errata by defect class

Entries labelled security or reliability that the classifier placed in the
kernel. One entry can be in several classes or in none.

| Releases | Kernel entries | Use after free, double free, reference counts | Overflow and bounds | Memory disclosure | Privilege and access checks | Races and locking | Hostile or malformed input named | Crash, hang or exhaustion named |
|---|---|---|---|---|---|---|---|---|
| 2.0 to 2.9 | 63 | 0 | 3 | 1 | 15 | 6 | 1 | 35 |
| 3.0 to 3.9 | 77 | 4 | 17 | 0 | 21 | 3 | 10 | 49 |
| 4.0 to 4.9 | 51 | 0 | 1 | 2 | 4 | 0 | 5 | 30 |
| 5.0 to 5.9 | 58 | 0 | 8 | 5 | 5 | 1 | 13 | 43 |
| 6.0 to 6.9 | 166 | 6 | 25 | 25 | 18 | 3 | 18 | 94 |
| 7.0 to 7.9 | 122 | 18 | 22 | 11 | 6 | 17 | 20 | 54 |
| 8.0 | 24 | 7 | 6 | 0 | 1 | 5 | 1 | 6 |

The lifetime column is the one that changes most. Nothing in 2.x, 4.x or 5.x
was classified there, and 7.x plus 8.0 hold more than all earlier releases
together. Part of that is wording: early entries say "crash" or "panic"
without naming the cause, and the classifier can only read the words.

## 4. Kernel lifetime errata, in order

Distinct kernel entries whose text names a use after free, a double free or
a reference-count error. The text is the erratum's own, cut at 190
characters.

- 2003-09-24, [3.2/019](https://www.openbsd.org/errata32.html#pfnorm), labelled security: Three cases of potential access to freed memory have been found in pf(4) . At least one of them could be used to panic pf with active scrub rules remotely.
- 2004-02-05, [3.3/015](https://www.openbsd.org/errata33.html#sysvshm), labelled security: A reference counting bug exists in the shmat(2) system call that could be used by an attacker to write to kernel memory under certain circumstances.
- 2017-08-03, [6.0/029](https://www.openbsd.org/errata60.html#p029_sigio), labelled reliability: A SIGIO-related use-after-free can occur in two drivers.
- 2018-02-02, [6.1/036](https://www.openbsd.org/errata61.html#p036_etherip), labelled security: If the EtherIP tunnel protocol was disabled, IPv6 packets were not discarded properly. This causes a double free in the kernel.
- 2018-04-21, [6.3/004](https://www.openbsd.org/errata63.html#p004_gif), labelled security: In the gif(4) interface, use the specified protocol for IPv6, plug a mbuf leak and avoid a use after free.
- 2021-01-13, [6.8/012](https://www.openbsd.org/errata68.html#p012_carp), labelled reliability: Use of bpf(4) on a carp interface could result in a use after free error.
- 2022-11-26, [7.2/006](https://www.openbsd.org/errata72.html#p006_vmm), labelled reliability: Incorrect reference counting and locking caused a vmm(4) performance regression.
- 2024-09-17, [7.4/021](https://www.openbsd.org/errata74.html#p021_nfs), labelled security: Avoid possible mbuf double free in NFS client and server implementation. Do not use uninitialized variable in error handling of NFS server.
- 2026-07-16, [7.8/042](https://www.openbsd.org/errata78.html#p042_nfs), labelled reliability: Fix double-free, memory leaks, and vnode references in NFS server.
- 2026-09-30, [7.8/062](https://www.openbsd.org/errata78.html#p062_sysvipc), labelled security: A reference counting bug could lead to use-after-free in the kernel. The ipcs(1) command stopped working after ABI change.
- 2026-09-30, [7.8/064](https://www.openbsd.org/errata78.html#p064_wgbind), labelled security: After wg(4) interface destruction a use-after-free could be triggered by incoming packets.
- 2026-09-30, [7.8/065](https://www.openbsd.org/errata78.html#p065_sysvsem), labelled security: Semaphore operation semop(2) could trigger a use-after-free in the kernel.
- 2026-10-20, [7.8/075](https://www.openbsd.org/errata78.html#p075_video), labelled security: Multiple bugs in video(4) could lead to use-after-free and kernel memory corruption.
- 2026-11-14, [7.9/049](https://www.openbsd.org/errata79.html#p049_kbind), labelled security: Fix a local root exploit through a reference count race in the vnode pager that can be triggered with kbind(2).
- 2026-11-26, [7.9/058](https://www.openbsd.org/errata79.html#p058_vnode), labelled security: Advisory locks on a device could use freed memory when revoke(2) ran concurrently.
- 2026-11-26, [8.0/024](https://www.openbsd.org/errata80.html#p024_swpgonly), labelled reliability: When memory was freed while it was being written to swap, the kernel counted it as still in swap and could panic.
- 2026-12-03, [7.9/060](https://www.openbsd.org/errata79.html#p060_wsdelete), labelled security: In wscons(4), a screen being deleted could be deleted again, resulting in a use-after-free.
- 2026-12-03, [7.9/065](https://www.openbsd.org/errata79.html#p065_pfkeyunref), labelled security: pf(4) leaked or used a freed state key when inserting a NAT state.
- 2026-12-10, [7.9/068](https://www.openbsd.org/errata79.html#p068_pfscrub), labelled security: Fix use-after-free in pf(4) tcp scrub rules.

Eleven of the nineteen are dated July 2026 or later.

## 5. Kernel memory-safety fixes labelled reliability

Among distinct kernel entries classified as lifetime or bounds errors, 40 are
labelled security and 25 are labelled reliability. Examples of the second
group, in the errata's own words:

- [3.3/002](https://www.openbsd.org/errata33.html#semget) (2003): "An improper bounds check in the semget(2) system
  call can allow a local user to cause a kernel panic."
- [6.0/030](https://www.openbsd.org/errata60.html#p030_sendsyslog) (2017): "A missing length check in sendsyslog()
  may result in a kernel panic."
- [6.8/012](https://www.openbsd.org/errata68.html#p012_carp) (2021): "Use of bpf(4) on a carp interface could result
  in a use after free error." The fix is [8cc342303f](https://github.com/openbsd/src/commit/8cc342303f91667c147f040fa665ccf3f912c9cd) (2021-01-04); the bugs@ thread
  is in the second-pass document.
- [7.3/022](https://www.openbsd.org/errata73.html#p022_vmm) (2023): stale register values restored on a virtual
  machine exit "could lead to memory corruption or kernel deadlocks".
- [7.8/042](https://www.openbsd.org/errata78.html#p042_nfs) (2026): "Fix double-free, memory leaks, and vnode
  references in NFS server."
- [7.8/054](https://www.openbsd.org/errata78.html#p054_shmat) (2026): "Prevent integer overflow in shmat(4)."

The label is therefore not a filter for "can an attacker reach this". A
reader who applies only entries labelled security skips kernel memory
errors that a local user or a network peer could trigger.

## 6. Errata in the sandboxing interfaces

Distinct entries about systrace(4), pledge(2) or unveil(2). Two further
2026 entries mention pledge in passing and are left out: ldconfig(8) losing
the "tmppath" promise, and the isakmpd(8) clean-up.

| Date | Erratum | Label | What it says | Commit on the main branch |
|---|---|---|---|---|
| 2006-10-07 | [3.8/019](https://www.openbsd.org/errata38.html#systrace) | security | Integer overflow in a systrace(4) ioctl: denial of service, limited kernel memory reads or local privilege escalation | [9631c790e3](https://github.com/openbsd/src/commit/9631c790e3ce4e49b23e83a84eeb7be2af9b569c) (2006-10-06), cites |
| 2015-07-26 | [5.6/028](https://www.openbsd.org/errata56.html#p028_execve) | reliability | Kernel memory leak an unprivileged user could trigger through execve under systrace | [e07063bfec](https://github.com/openbsd/src/commit/e07063bfec51820aa0e8d5e08a80799f4f7be380) (2015-07-22), cites |
| 2016-03-16 | [5.9/003](https://www.openbsd.org/errata59.html#p003_pledge) | reliability | Wrong path processing in `pledge_namei()` terminated pledged programs | [8e928e0dc5](https://github.com/openbsd/src/commit/8e928e0dc5a7c936a60c76cc0da3c2de10b6f990) (2016-03-13), by change |
| 2019-01-27 | [6.4/013](https://www.openbsd.org/errata64.html#p013_unveil) | security | "The unveil() system call can leak memory." | [9f533da5a0](https://github.com/openbsd/src/commit/9f533da5a0879a41ca9dfff3fabe43f9d3ae2c20) (2019-01-21), cites |
| 2023-11-21 | [7.4/003](https://www.openbsd.org/errata74.html#p003_patch) | reliability | patch(1) with an explicit patch file failed because of "overeager unveil(2) restrictions" | [111e0f2c1e](https://github.com/openbsd/src/commit/111e0f2c1ef30bf25ee5a15c0939396c0bbad946) (2023-10-25), cites |
| 2025-07-01 | [7.7/008](https://www.openbsd.org/errata77.html#p008_pledge) | reliability | An ioctl that pledge lets through could crash the kernel when called on something that is not a file | [948e6e0c52](https://github.com/openbsd/src/commit/948e6e0c521884ee0bda5da1c83d4ba4d52268e1) (2025-06-29), cites |
| 2026-02-27 | [7.8/015](https://www.openbsd.org/errata78.html#p015_tmppath) | security | Userland stops using the pledge promise "tmppath" before the kernel removes it | [bdbab32688](https://github.com/openbsd/src/commit/bdbab326880b3548426b015e189d94c2602edcf0) (2026-02-23), part of the patch |
| 2026-02-27 | [7.8/016](https://www.openbsd.org/errata78.html#p016_pledge_sysctl) | security | The message logged for a sysctl blocked by pledge raced inside pty(4) | [86eebbd0ab](https://github.com/openbsd/src/commit/86eebbd0ab27175dcb4cd3415f2177ed890c87d3) (2026-02-09), confirmed by the [stable-branch notice](https://marc.info/?l=openbsd-cvs&m=177222743015556) |
| 2026-03-04 | [7.7/024](https://www.openbsd.org/errata77.html#p024_pledgepaths) | security | The pledge rule that permits certain libc paths made stricter | [afd18cc2b3](https://github.com/openbsd/src/commit/afd18cc2b31ac8698af53366d0d3b9ef5f9bfa11) (2026-03-02) and [c883e836f4](https://github.com/openbsd/src/commit/c883e836f48a8ca9ee3be9de6ebf4b36751f2196) (2026-02-26) |
| 2026-03-04 | [7.7/025](https://www.openbsd.org/errata77.html#p025_unveil_mount) | security | "unveil(2) traversals could misbehave crossing mountpoints." | [b85dd4aff9](https://github.com/openbsd/src/commit/b85dd4aff9bc3043b3d37b030387f5ece8c2c5b9) (2026-03-03), cites |
| 2026-03-10 | [7.8/021](https://www.openbsd.org/errata78.html#p021_calendar) | reliability | calendar(1) rebuilt without "tmppath"; "The calendar binary was missing from previous syspatch." | see section 8 |
| 2026-03-15 | [7.7/028](https://www.openbsd.org/errata77.html#p028_recvfd) | security | The "recvfd" promise should not kill a process that receives a bad descriptor | [7ed008f956](https://github.com/openbsd/src/commit/7ed008f9564d36435bd789cd2da574d6a032ea7a) (2026-03-13) |
| 2026-03-19 | [7.8/023](https://www.openbsd.org/errata78.html#p023_calendar) | reliability | "calendar(1) could not send mail due to missing unveil." | [a40e44c682](https://github.com/openbsd/src/commit/a40e44c6827aaf0fdd43dce38f0034961eff65fc) (2026-03-16) |
| 2026-08-22 | [7.8/047](https://www.openbsd.org/errata78.html#p047_nipledge) | reliability | A race in the pledge path check could panic the kernel | [ae3832a137](https://github.com/openbsd/src/commit/ae3832a137130ad6d04943c9a0018d26e52dad76) (2026-08-15) |
| 2026-11-05 | [7.9/044](https://www.openbsd.org/errata79.html#p044_unveil) | reliability | "With unveil(2), an obscure filesystem use could lock the kernel." | [75aeab2820](https://github.com/openbsd/src/commit/75aeab2820349d6c0d785c1c1bd3a4271a8f83a9) (2026-11-04) |

- Six entries in twenty years (2006 to 2025), then eleven in 2026, nine of
  them in the table.
- Three kinds recur: a memory or lifetime error inside the checking code
  (2006, 2015, 2019, 2026); a rule that was wrong about paths (2016, 2026
  twice); and a program whose own list did not match what it does (2023,
  2026 twice).
- The systrace entry of 2006 is the only one in this table whose text says
  privilege escalation.

## 7. Kernel errata matched to commits, 2020 to 2025

The notice is the announce@ message for the erratum, as a permanent
marc.info link. The notices restate the errata page in a few lines and add
nothing to it.

| Erratum | Notice | What it says | Commit on the main branch | Match |
|---|---|---|---|---|
| [6.6/020](https://www.openbsd.org/errata66.html#p020_vmm_pvclock) | [announce@ 2020-02-16](https://marc.info/?l=openbsd-announce&m=158188431430610) | "A missing range check in the vmm pvclock allows a guest to write to host memory." | [93463ba7fc](https://github.com/openbsd/src/commit/93463ba7fc1f95c375db4598fafba999398a7114) (2020-02-15) | cites |
| [6.6/022](https://www.openbsd.org/errata66.html#p022_sysctl) | [announce@ 2020-03-10](https://marc.info/?l=openbsd-announce&m=158385798804949) | "Missing input validation in sysctl(2) can be used to crash the kernel." | [5ce64eef94](https://github.com/openbsd/src/commit/5ce64eef948c7f368c4a2f4130eb9e9b2fe88b1a) (2020-03-09) | by change |
| [6.6/023](https://www.openbsd.org/errata66.html#p023_sosplice) | [announce@ 2020-03-12](https://marc.info/?l=openbsd-announce&m=158404301232605) | Outbound broadcast or multicast from a spliced socket can crash the kernel | [aa1987fe7c](https://github.com/openbsd/src/commit/aa1987fe7ce43547b96c53f0bcd1bcbc69d88e5a) (2020-03-11) | cites |
| [6.6/025](https://www.openbsd.org/errata66.html#p025_drm) | [announce@ 2020-04-17](https://marc.info/?l=openbsd-announce&m=158716773512264) | "There was an incorrect test for root in the DRM Linux compatibility code." | [5f63ba2245](https://github.com/openbsd/src/commit/5f63ba22450d71a96f3bb08ab959e711f9572f11) (2020-04-17) | cites |
| [6.7/011](https://www.openbsd.org/errata67.html#p011_shmget) | [announce@ 2020-07-09](https://marc.info/?l=openbsd-announce&m=159430764705218) | "shmget IPC_STAT leaked some kernel data." | [464b9e490f](https://github.com/openbsd/src/commit/464b9e490f2a1ac3e43c1dd16ffd344d9bbc61e0) (2020-07-08) | confirmed by the [stable-branch notice](https://marc.info/?l=openbsd-cvs&m=159430498004113) |
| [6.7/012](https://www.openbsd.org/errata67.html#p012_tty) | [announce@ 2020-07-15](https://marc.info/?l=openbsd-announce&m=159484764209174) | "tty subsystem abuse can impact performance badly." | [8bdc3b628e](https://github.com/openbsd/src/commit/8bdc3b628e1c1262385a1eb878e26a24a3bb929b) (2020-07-14) | by change |
| [6.7/013](https://www.openbsd.org/errata67.html#p013_tty) | [announce@ 2020-07-21](https://marc.info/?l=openbsd-announce&m=159536739900733) | "Only pty devices need reprint delays." | [2df268a157](https://github.com/openbsd/src/commit/2df268a15789180a6dc2e6ac48bb86caa4610545) (2020-07-20) | cites |
| [6.7/024](https://www.openbsd.org/errata67.html#p024_mmap) | [announce@ 2020-10-05](https://marc.info/?l=openbsd-announce&m=160194938421765) | mmap can exhaust kernel memory for certain shared mappings | [c37ebb0f2d](https://github.com/openbsd/src/commit/c37ebb0f2d42c8d3dcd63e58253f5c9e8bd32c0c) (2020-10-04) | cites |
| [6.8/009](https://www.openbsd.org/errata68.html#p009_exit) | [announce@ 2020-12-08](https://marc.info/?l=openbsd-announce&m=160744668411124) | Exit of a multithreaded program could report the wrong exit code | [00349993d5](https://github.com/openbsd/src/commit/00349993d5110f1cb320adcfb59c64d11e261fab) (2020-11-16) | cites |
| [7.0/002](https://www.openbsd.org/errata70.html#p002_bpf) | [announce@ 2021-10-30](https://marc.info/?l=openbsd-announce&m=163561063030740) | "Opening /dev/bpf too often could lead to resource exhaustion." | [828d9ca10a](https://github.com/openbsd/src/commit/828d9ca10a14650191d1f0b9efe06892f7459546) (2021-10-23) | uncertain |
| [7.0/003](https://www.openbsd.org/errata70.html#p003_uipc) | [announce@ 2021-10-30](https://marc.info/?l=openbsd-announce&m=163562113502065) | "The kernel could leak memory when closing unix sockets." | [6cfc9990f5](https://github.com/openbsd/src/commit/6cfc9990f5d5342b9f9d525711cf9073055db58a) (2021-10-30) | cites |
| [7.0/005](https://www.openbsd.org/errata70.html#p005_unpcon) | [announce@ 2021-11-25](https://marc.info/?l=openbsd-announce&m=163786889617911) | "An unprivileged user could crash the kernel by using UNIX-domain sockets in multiple threads." | [d320ed92c4](https://github.com/openbsd/src/commit/d320ed92c47559083575c4601e276f981364ba6a) (2021-11-17) | by change |
| [7.0/008](https://www.openbsd.org/errata70.html#p008_mrt) | [announce@ 2021-12-15](https://marc.info/?l=openbsd-announce&m=163960306309593) | "If multicast routing is used, kernel memory is leaked to userland." | [1823cafe65](https://github.com/openbsd/src/commit/1823cafe65caf80f9a4cb5fb7a691e021b9f1232) (2021-12-15) | cites |
| [7.1/003](https://www.openbsd.org/errata71.html#p003_kqueue) | [announce@ 2022-05-15](https://marc.info/?l=openbsd-announce&m=165265166119526) | "The kernel could crash due to a race in kqueue." | [1789dd4eb9](https://github.com/openbsd/src/commit/1789dd4eb95259e423d89763d5da99ea11950664) (2022-05-12) | cites |
| [7.2/015](https://www.openbsd.org/errata72.html#p015_vmm) | [announce@ 2023-01-21](https://marc.info/?l=openbsd-announce&m=167431593423389) | "vmm(4) exposed unsupported cpuid feature flags to guests." | [fbddb143ad](https://github.com/openbsd/src/commit/fbddb143adfdac0535cb24c50035f98acdd09915) (2023-01-19) | cites |
| [7.3/008](https://www.openbsd.org/errata73.html#p008_elf) | [announce@ 2023-07-12](https://marc.info/?l=openbsd-announce&m=168916653319073) | "Incomplete validation of ELF headers in execve(2)." | [aa8d54b2e0](https://github.com/openbsd/src/commit/aa8d54b2e065759960ba672837a0edcbe2580b67) (2023-07-12) | cites |
| [7.5/010](https://www.openbsd.org/errata75.html#p010_elf) | [announce@ 2024-09-17](https://marc.info/?l=openbsd-announce&m=172652531420772) | "Invalid ELF files could result in kernel crash." | [ebd6ceecbc](https://github.com/openbsd/src/commit/ebd6ceecbc40bf8f1e51766240a021a55ffdbe01) (2024-09-15) | cites |

- **The erratum's name can point at the wrong function.** The entry called
  "shmget" says a shared-memory call leaked kernel data. The commit that
  the stable-branch notice ties to it ("this is 6.6/033_shmget.patch.sig")
  changes only `sysv_sem.c` and describes information leaks in the
  semaphore control call. Matching an erratum to code by its name or its
  one-line text alone would have looked in the wrong file.
- **Same day from report to fix, one day to erratum.** The multicast
  routing entry (7.0/008) comes from two reports sent to the public bugs@
  list on 2021-12-15; the commit is dated the same day and the erratum the
  next. The threads are in the second-pass document.
- **Two ELF-loader entries fourteen months apart** (7.3/008 and 7.5/010):
  validating what `execve` reads from an executable was fixed, then fixed
  again.
- **Two errata are about what a guest can do to the host** (6.6/020) or
  see from it (7.2/015).

## 8. Errata that corrected errata, and the patch tool itself

- **A binary patch that left one program out.** Errata 7.7/021 and 7.8/015
  (2026-02-27) rebuilt userland without the "tmppath" promise so the kernel
  could drop it. Eleven days later [7.8/021](https://www.openbsd.org/errata78.html#p021_calendar) says "The calendar
  binary was missing from previous syspatch." Between the two, the patched
  kernel refused the promise the old binary still asked for. Nine days after
  that, [7.8/023](https://www.openbsd.org/errata78.html#p023_calendar) fixes the rebuilt program again. The bugs@
  threads are in the second-pass document.
- **A retracted binary patch.** [announce@ 2022-04-23](https://marc.info/?l=openbsd-announce&m=165070343704059) (2022-04-23) retracts the first
  7.1 binary patch: "A mistake was made in generating the syspatch(8)
  binary update". It blocked later updates and could not be reverted. The
  source patch was correct. [7.1/001](https://www.openbsd.org/errata71.html#p001_wifi) now carries manual recovery
  steps.
- **The patch tool needing a patch.** [6.4/002](https://www.openbsd.org/errata64.html#p002_syspatch) (2018): "The
  syspatch utility incorrectly handles symbolic links." [7.8/001](https://www.openbsd.org/errata78.html#p001_syspatch)
  ([announce@ 2025-10-27](https://marc.info/?l=openbsd-announce&m=176158835604677), 2025-10-26): the tool is confused by aliased device nodes and
  fails, "probably because /usr is not a separate filesystem"; the entry
  gives steps to run by hand.
- **Incomplete fixes in imported code.** [7.7/007](https://www.openbsd.org/errata77.html#p007_xserver) (2025):
  "Previous fix for X11 server was incomplete." [7.6/011](https://www.openbsd.org/errata76.html#p011_expat) (2025):
  a regression "introduced by previous errata". [7.8/010](https://www.openbsd.org/errata78.html#p010_unbound)
  (2025): an "incomplete mitigation".
- **A reintroduced overflow**, in the oldest pages: [2.3/009](https://www.openbsd.org/errata23.html#resolver) says a
  buffer overflow in the resolver "was re-introduced accidentally".

## 9. Every patch compared with the main branch

Added on 2026-12-20. A script took the lines each patch adds and removes and
looked for the same lines in main-branch commits to the same files, from 150
days before the erratum to 45 days after. The result for each erratum is in
[openbsd-errata-commits.tsv](openbsd-errata-commits.tsv): the share of the
patch's lines found, and the commits they were found in.

| Releases | Errata compared | At least 90% found | 60 to 89% | 30 to 59% | Less |
|---|---|---|---|---|---|
| 2.5 to 2.9 (the pages of 2.2 to 2.4 give no dates) | 122 | 92 | 9 | 2 | 19 |
| 3.0 to 3.9 | 246 | 206 | 19 | 8 | 13 |
| 4.0 to 4.9 | 124 | 104 | 7 | 4 | 9 |
| 5.0 to 5.9 | 181 | 128 | 22 | 5 | 26 |
| 6.0 to 6.9 | 324 | 269 | 19 | 9 | 27 |
| 7.0 to 7.9 | 326 | 272 | 19 | 14 | 21 |
| 8.0 | 32 | 29 | 1 | 0 | 2 |
| All | 1,355 | 1,100 | 96 | 42 | 117 |

- **How good the matches are.** Of the 21 errata matched by a reader in
  sections 6 and 7, the script found the same commit for 19 and none for the
  other two (5.9/003 and 7.2/015, where the stable branch got a different
  change). One of the 19, 6.7/011, the reader had first failed to find. In a
  random sample of 55 from the first version's 90% group, 54 commits fitted
  their erratum; the other (3.2/016) imports a whole new sendmail version and
  names a different flaw. Below 90% a match may be only one part of the fix.
- **Not compared:** patches to X11 and other trees that are not in the clone,
  errata without a date or a patch, and release 2.1, whose archive does not
  exist. Commits after 2026-11-30 are not in the clone.

### The fix is public before the erratum

The time from the main-branch commit to the erratum, for errata that match one
commit with at least 90% of their lines. An erratum issued for two releases
counts once, from its earliest date. No wait longer than 150 days can show.

| Errata of | Label | Errata | Median | Three in four within | Longest | 7 days or more |
|---|---|---|---|---|---|---|
| 2018 to 2025 | security | 86 | 1 day | 3 days | 41 days | 10 |
| 2018 to 2025 | reliability | 97 | 6 days | 13 days | 71 days | 45 |
| 2026 | security | 35 | 8 days | 12 days | 36 days | 19 |
| 2026 | reliability | 23 | 6 days | 11 days | 16 days | 11 |

- The rule that makes one erratum of two entries is not written down here. A recount on 2026-12-21 that took an erratum as its name and commits got 36 security errata for 2026 and 20 at 7 days or more, with the same median and longest; the 35 below are the ones checked by hand.
- In 2026 half of these security fixes were readable in the public source for
  eight days or more before users of a release had a patch. All 35 matches
  were checked by hand. With the errata that need several commits, counted
  from the last of them, the medians are 8.5 days for 2026 and 2 days for
  2018 to 2025.
- The wait is longer in the second half of the year (median 9 days, 26
  errata) than in the first (3 days, 9 errata). The errata of that half come
  in batches, several on one date, so a fix waits for the next batch. That is
  a reading of the dates; no statement by the project was looked for.
- The two longest of 2026 are both use-after-free or stale-state faults in
  pf(4): [7.9/068](https://www.openbsd.org/errata79.html#p068_pfscrub), 36 days after [a618131867](https://github.com/openbsd/src/commit/a61813186729406f5717b1a1365caed753018493) (2026-11-04), and
  [7.9/065](https://www.openbsd.org/errata79.html#p065_pfkeyunref), 22 days after [f27c44dee2](https://github.com/openbsd/src/commit/f27c44dee25dd1468ed50ea2e74c7f324a3054d6) (2026-11-11).

## Suggestions for the plans

These are observations for whoever writes the plans. None is a decision,
except where one is named.

1. **Do not triage upstream errata by label.** Section 5: kernel overflows and
   use-after-free fixes are labelled reliability more than a third of the
   time. A derived system that tracks OpenBSD would take every kernel erratum.
2. **Expect the rate to stay high.** Section 2: 2026 has more than twice
   the entries of any year since 2001. A process sized for three errata a
   month meets twenty.
3. **Test a binary patch as a set.** Section 8: a kernel change and the
   programs that depend on it went out in separate steps, and one program
   was left behind. A check that every binary touched by a source patch is
   in the package would have caught it; so would running the daily jobs on
   a patched machine.
4. **Keep a recovery path that does not need the patch tool.** Section 8:
   twice the published remedy was a list of commands to type by hand.
5. **Match errata to code through the commit notice.** Section 7: the name
   and the summary line are not reliable pointers to the file.
6. **Treat the confinement code as attack surface of its own.** Section 6:
   the checking code has had its own overflows, leaks and races since 2006.
7. **Say which publication starts the clock.** Section 9: the target times of
   [plan 24](../plans/24-vulnerability-response.md) run "from upstream's
   publication". In 2026 the fix was public a median of eight days before the
   erratum. Decided on 2026-12-20: from the erratum (decision HE).

## Not covered

- Releases before 2.0 have no errata pages.
- Component and class counts carry the classifier error stated above.
- The matches of section 9 rest on changed lines, not on reading: except for
  the samples and the 2026 security errata, nobody has compared the commit
  message with the erratum.
- 117 errata have no usable match, and 138 only a partial one.
- What a patch changes was not studied further: nothing here says whether the
  fix in the stable branch is complete.
