# OpenBSD tech@: how security designs were argued, 2002 to 2026

`tech@` is OpenBSD's list for patches and design discussion. The earlier passes
read `bugs@` ([first](openbsd-list-mirror-findings.md),
[second](openbsd-bugs-list-second-pass.md)) and showed what broke. This one
shows why things were built as they are: what was proposed, who objected, what
was corrected and what was refused. Nothing here is a design decision; those
are in the [plans index](../plans/README.md).

## Scope and method

- **Source.** The local, git-ignored `mail-archive/` mirror of
  `gmane.os.openbsd.tech`: 107,273 articles, February 2002 to 16 December 2026, in
  33,780 threads by their reply headers.
- **Selection.** A script marked 3,107 threads: 2,202 by a topic word in the
  subject, 905 by a strong term in the text. From lists of these, sorted by
  topic and length, 311 cases were picked by subject line. A case is a thread
  with the mails of the same subject sent within 60 days; together they hold
  395 threads and 3,133 messages. The choice favours long threads and
  de Raadt's, so counts from it say nothing about the list as a whole.
- **Reading.** Sixteen reader agents on a smaller model read the cases and
  noted proposal, objection, correction, outcome and commit. Long threads were
  read without quoted text and without the diffs; a few long ones were skimmed.
- **Outcomes** as the readers noted them: 84 committed as proposed, 103
  committed in a changed form, 32 rejected, 24 dropped without an answer, 68
  not known. "Not known" often means that no commit was found.
- **Checking.** A script compared the readers' 1,371 quotes with the cited
  lines: 17 differed, by a neighbouring line or a character. Every cited
  commit exists in the `openbsd-src/` clone, which ends on 2026-11-30.
  Five fresh readers then looked for errors in the draft of this document and
  raised 46 objections. Each was looked up in the mails and commits; nearly all
  led to a correction. Two more readers checked the corrected text and raised
  eight further points, seven of them right.
- **Links** are marc.info's permanent links, looked up by Message-ID. The
  Gmane number locates the message in the mirror.
- **Names.** Developers are named for what they wrote on the list. People from
  outside the project are described, not named.

## 1. pledge and unveil: what they are for

### They bind the program itself, not what it runs

- **unveil does not survive exec** ([tech@ 2021-06-14, Gmane 82991](https://marc.info/?l=openbsd-tech&m=162367802104713), 2021). A reader pointed out that
  a process with execute permission on a path can run another program and lose
  its restrictions, and that the manual did not say so. Theo de Raadt: the two
  calls exist for a process to protect against its own misbehaviour, and "If
  you use "exec", you have intentionally and visibly opened an escape hatch"
  ([tech@ 2021-06-14, Gmane 82994](https://marc.info/?l=openbsd-tech&m=162367954705721)). Claudio Jeker: the calling program cannot know what the next one
  needs, and it was realised during development that keeping unveil over exec
  is "kind of impossible without weakening unveil()" ([tech@ 2021-06-15, Gmane 83028](https://marc.info/?l=openbsd-tech&m=162377844000712)).
- **pledge does have an exec form, and it took two tries.** In April 2016 a
  request to keep promises across exec was met with "SHOW a program which needs
  it right now"; none was shown in the thread ([tech@ 2016-04-10, Gmane 49548](https://marc.info/?l=openbsd-tech&m=146031784408565), [tech@ 2016-04-15, Gmane 49674](https://marc.info/?l=openbsd-tech&m=146070689209585)). In
  October 2017 a patch came with a use: running untrusted code from a web page
  ([tech@ 2017-10-08, Gmane 60530](https://marc.info/?l=openbsd-tech&m=150745551330053)). De Raadt already had a version in progress ([tech@ 2017-10-08, Gmane 60539](https://marc.info/?l=openbsd-tech&m=150746609731759)), and the
  second argument of pledge became the promises of the next program:
  [4ea7ed56bd](https://github.com/openbsd/src/commit/4ea7ed56bd1c71560696216439fcb657286d6443) (2017-12-12).
- **Restrictions put on from outside were not wanted** ([tech@ 2015-07-20, Gmane 43130](https://marc.info/?l=openbsd-tech&m=143737925301649), July 2015,
  when pledge was still called tame). A developer wrote a wrapper command, as
  an exercise and without claiming it was a good idea. Ted Unangst: programs
  that do not expect it need very permissive options and may still fail
  ([tech@ 2015-07-20, Gmane 43139](https://marc.info/?l=openbsd-tech&m=143740834710502)). De Raadt: the purpose is to let a programmer separate set-up
  from the main loop; a user cannot know from outside what a program needs
  ([tech@ 2015-07-20, Gmane 43141](https://marc.info/?l=openbsd-tech&m=143741052411159)).

### A shared promise is a grant to everyone who holds it

The same answer was given again and again to requests to widen a promise:

- chroot under "rpath" ([tech@ 2017-07-18, Gmane 59096](https://marc.info/?l=openbsd-tech&m=150034586726044), 2017): it would give the call to more than
  350 programs. Do it before pledge instead ([tech@ 2017-07-18, Gmane 59101](https://marc.info/?l=openbsd-tech&m=150036453806428)).
- raw IP headers under "inet" ([tech@ 2017-03-11, Gmane 56369](https://marc.info/?l=openbsd-tech&m=148922190808731), 2017): one program wants it, 300
  others would gain the risk ([tech@ 2017-03-11, Gmane 56377](https://marc.info/?l=openbsd-tech&m=148925025714275)).
- more packet-filter controls under "pf" ([tech@ 2018-04-30, Gmane 64083](https://marc.info/?l=openbsd-tech&m=152513888505794), 2018): split the program
  in two instead ([tech@ 2018-05-01, Gmane 64093](https://marc.info/?l=openbsd-tech&m=152516936905756)).
- setting the clock with `clock_settime` ([tech@ 2026-02-15, Gmane 106906](https://marc.info/?l=openbsd-tech&m=177117560426946), 2026): pledge is a
  minimal mechanism for OpenBSD's own parts ([tech@ 2026-02-15, Gmane 106907](https://marc.info/?l=openbsd-tech&m=177117732027764)).
- a receive option under "inet" ([tech@ 2026-04-16, Gmane 107748](https://marc.info/?l=openbsd-tech&m=177629032327631), 2026): de Raadt called it scope
  creep ([tech@ 2026-04-17, Gmane 107764](https://marc.info/?l=openbsd-tech&m=177644228726793)). The author set the option before pledge and needed no
  change ([tech@ 2026-04-18, Gmane 107765](https://marc.info/?l=openbsd-tech&m=177645183001969)).

The usual way out is "hoisting": do the dangerous step first, then restrict
([tech@ 2017-07-18, Gmane 59126](https://marc.info/?l=openbsd-tech&m=150039181215558)). A broad early promise, "ioctl", went the other way: it was split
into "tape" and "bpf" once the uses were known ([tech@ 2017-01-22, Gmane 55449](https://marc.info/?l=openbsd-tech&m=148514354919941), 2017;
[b90d0acdeb](https://github.com/openbsd/src/commit/b90d0acdeb38df181fb359762561863e3131b7a4) (2017-01-23)) and later removed.

### What went wrong in the mechanisms

- **unveil borrowed pledge's flags** ([tech@ 2018-07-30, Gmane 65666](https://marc.info/?l=openbsd-tech&m=153295219406589), 2018). The check looked at
  four of them and allowed the rest, so chmod(2) worked on a path opened only
  for reading. Bob Beck said tying the two together had been a convenience
  that would "bite us in the long term" ([tech@ 2018-08-04, Gmane 65791](https://marc.info/?l=openbsd-tech&m=153340066015993)). unveil got its own flags,
  set in each system call: [e1a6e22610](https://github.com/openbsd/src/commit/e1a6e22610ac903571d6f6d9b3fe485ff45b5a75) (2018-08-05).
- **A vanished device was treated as a violation** ([tech@ 2016-01-18, Gmane 47642](https://marc.info/?l=openbsd-tech&m=145311819732168), 2016). Pulling
  out a USB sound card left a dead descriptor, and the next ioctl killed the
  sound server. It now gets an error: [3c7289dade](https://github.com/openbsd/src/commit/3c7289dadec1374913ea6fc657d5826f8316f04a) (2016-01-19).
- **Silent refusals hide mistakes.** Since 2019 process accounting records
  unveil violations ([tech@ 2019-07-18, Gmane 71261](https://marc.info/?l=openbsd-tech&m=156345927527357); [fa19a60356](https://github.com/openbsd/src/commit/fa19a603562d38a782e3af3e400c9fc30f18c68e) (2019-07-25)). An early hit was the packet
  logger. The refusal was harmless, but it showed that the program had always
  opened its device for writing without needing to ([tech@ 2019-07-18, Gmane 71263](https://marc.info/?l=openbsd-tech&m=156346489429168)).
- **openat() is not a boundary** ([tech@ 2026-10-04, Gmane 109927](https://marc.info/?l=openbsd-tech&m=179114222343483), October 2026). It ignores the
  directory it is given when the path is absolute. De Raadt proposes a lock on
  the directory descriptor itself, because a flag on each call will not be set
  by an attacker. A tester found that on a locked directory "./../." silently
  opened that same directory instead of failing ([tech@ 2026-10-05, Gmane 109955](https://marc.info/?l=openbsd-tech&m=179121986894293)). De Raadt added
  that a descriptor opened through a locked one should be locked too
  ([tech@ 2026-10-05, Gmane 109956](https://marc.info/?l=openbsd-tech&m=179122022594616)), acknowledged two problems ([tech@ 2026-10-05, Gmane 109957](https://marc.info/?l=openbsd-tech&m=179122181495830)) and sent a newer diff
  ([tech@ 2026-10-09, Gmane 110050](https://marc.info/?l=openbsd-tech&m=179156137930957)). Still a draft in the last message mirrored, and not in the
  clone.

### What went wrong in the programs

- **The promise shows the design fault.** ldapd's child was killed for
  removing its sockets. Adding the promise stopped the crash but not the
  fault: the child was in a chroot and could not reach them ([tech@ 2016-01-16, Gmane 47613](https://marc.info/?l=openbsd-tech&m=145294090230965),
  [tech@ 2016-01-16, Gmane 47614](https://marc.info/?l=openbsd-tech&m=145294141531030), 2016). The parent does it now: [fbd12f3eb5](https://github.com/openbsd/src/commit/fbd12f3eb579cc8103a66bfc90a0260298486bed) (2016-01-17).
- **Nobody traced the shutdown path.** A promise was taken from ldpd's engine
  on the wrong belief that another process removed the socket ([tech@ 2020-06-19, Gmane 76825](https://marc.info/?l=openbsd-tech&m=159257289731480),
  2020); fixed by not removing it at all: [b0e92afdb4](https://github.com/openbsd/src/commit/b0e92afdb4c1febd6a9c51d593bd84477c9b51f6) (2020-06-22). The reason was spelled
  out in 2023: removing a socket needs write access to its directory
  ([tech@ 2023-10-22, Gmane 95562](https://marc.info/?l=openbsd-tech&m=169795896810311)), and an attacker in that process could then fill it
  ([tech@ 2023-10-22, Gmane 95563](https://marc.info/?l=openbsd-tech&m=169799505122983)).
- **A mode nobody tested.** A tighter promise for ftp(1) broke its interactive
  mode. De Raadt: "No pledge/unveil work unless you test *ALL PROGRAM
  BEHAVIOURS*" ([tech@ 2020-05-03, Gmane 75791](https://marc.info/?l=openbsd-tech&m=158852281714088), 2020).
- **Lists scattered through the code.** An unveil patch for yacc unveiled each
  file just before opening it, left it on the list afterwards and never locked
  the list. De Raadt's advice: work out all the paths first, unveil them, then
  lock ([tech@ 2018-09-25, Gmane 66678](https://marc.info/?l=openbsd-tech&m=153788322430552), 2018). No version was committed.
- **An exact list broke a feature.** ospfd reads files named by "include", so
  listing only its main configuration file broke that ([tech@ 2018-10-26, Gmane 67200](https://marc.info/?l=openbsd-tech&m=154056975602960), 2018). The
  parent got the whole tree read-only, plus the right to remove its control
  socket: [bb8a822fce](https://github.com/openbsd/src/commit/bb8a822fcedd11ea213cf69e175ddae8fd5130ab) (2018-10-29).
- **A wrong check hid a failure** ([tech@ 2024-02-13, Gmane 97178](https://marc.info/?l=openbsd-tech&m=170784675706757), 2024). lpd's control process
  called chroot after giving up root, which cannot work ([tech@ 2024-03-22, Gmane 97549](https://marc.info/?l=openbsd-tech&m=171112783522688)), and
  compared the result with 1 instead of -1, so nobody noticed ([tech@ 2024-03-23, Gmane 97550](https://marc.info/?l=openbsd-tech&m=171112812022865)). Fix:
  [12690b1543](https://github.com/openbsd/src/commit/12690b15432155c8cdd2d0cd268bc11c914fd725) (2024-03-22).
- **A safe mode that has to be asked for.** A read-only option for tftpd
  became the default during review ([tech@ 2022-10-02, Gmane 90649](https://marc.info/?l=openbsd-tech&m=166473527921597), [tech@ 2022-10-04, Gmane 90659](https://marc.info/?l=openbsd-tech&m=166484356000650), 2022;
  [a5c6d06ac9](https://github.com/openbsd/src/commit/a5c6d06ac9db4ed3b93605b6c59da2da7cf6a388) (2022-10-04)).

## 2. Exploit mitigations

### The argument for them

- De Raadt's summary of January 2003 ([tech@ 2003-01-30, Gmane 3427](https://marc.info/?l=openbsd-tech&m=104391783312978)) sets out four changes: honest
  page permissions, no page both writable and executable, a separate
  read-only segment, and stack canaries. It also says which hardware cannot
  enforce them. The claim has stayed modest since: single mitigations are
  weak, together they are several hurdles ([tech@ 2015-01-14, Gmane 40523](https://marc.info/?l=openbsd-tech&m=142125439922416), 2015).
- **What they do not do is also said.** Philip Guenther on Meltdown, 2018: "Do
  KARL or other features of OpenBSD mitigate this?  Not particularly"
  ([tech@ 2018-01-05, Gmane 62378](https://marc.info/?l=openbsd-tech&m=151521435721902)). KARL is the relinking of the kernel in random order.
- **A new one is measured against those already there** ([tech@ 2025-10-28, Gmane 105580](https://marc.info/?l=openbsd-tech&m=176173191311272), October
  2025). An outsider proposed a secret cookie for each system call. One reply
  asked for a program that could be abused before the patch and not after
  ([tech@ 2025-10-29, Gmane 105582](https://marc.info/?l=openbsd-tech&m=176173698915831)). De Raadt listed the layers the proposal had left out and said
  the cookie would add a new pointer that an attacker can use to reach it
  ([tech@ 2025-10-29, Gmane 105586](https://marc.info/?l=openbsd-tech&m=176175324400465)). Nothing followed in the thread.

### Rolling them out

- **Refuse, but name the exceptions.** In May 2016 mappings that are both
  writable and executable were refused by default, with a log line, except on
  file systems mounted with "wxallowed" ([9f25ea0444](https://github.com/openbsd/src/commit/9f25ea0444789356f96f36dfcfb511298f4ea099) (2016-05-27)). Two days later test
  snapshots carried a looser version that only warned, to find out what to
  repair first ([tech@ 2016-05-29, Gmane 50578](https://marc.info/?l=openbsd-tech&m=146454510731369)). From June an offending program was killed unless it
  came from such a file system ([2a47cb8bcf](https://github.com/openbsd/src/commit/2a47cb8bcf5c1a803881ff1839559a40cb6c1cec) (2016-06-04)).
- **Allow the exception, name it, remove it.** In 2019 system calls were
  limited to libc, the loader and, because of Go, the main program
  ([tech@ 2019-11-27, Gmane 73008](https://marc.info/?l=openbsd-tech&m=157488907117170); [e50417250f](https://github.com/openbsd/src/commit/e50417250fb1d11dd90538c8f1a10723b2e4b3af) (2019-11-29)). A test build without the exception showed who
  depended on it: Go and one other compiler ([tech@ 2019-11-30, Gmane 73062](https://marc.info/?l=openbsd-tech&m=157514259426960)). The check was
  switched off for some days because people had not crossed the ABI change,
  then on again ([08781a210e](https://github.com/openbsd/src/commit/08781a210ed8f36dc00e5855a50025af6174a8a7) (2019-12-09)). syscall(2), the call that can make any other
  call, went in December 2023 ([tech@ 2023-10-27, Gmane 95626](https://marc.info/?l=openbsd-tech&m=169841790407370); [cafeb892b1](https://github.com/openbsd/src/commit/cafeb892b121ee89c39c2b940e8ccd6950f50009) (2023-12-12)), and since January
  2024 each call is pinned to its own address ([tech@ 2023-12-30, Gmane 96520](https://marc.info/?l=openbsd-tech&m=170396269502197); [f0efa6a8e7](https://github.com/openbsd/src/commit/f0efa6a8e790520036d4f9bfcf38bd97d6219676) (2024-01-16)).
- **Rewriting system files at boot must be atomic** ([tech@ 2016-04-25, Gmane 49807](https://marc.info/?l=openbsd-tech&m=146159002802803), 2016). On the
  first version of the libc relink Mark Kettenis asked whether there was a
  moment with no valid libc installed ([tech@ 2016-04-25, Gmane 49814](https://marc.info/?l=openbsd-tech&m=146160041907296)). The answer was the safe mode
  of install(1), which renames a finished copy into place ([tech@ 2016-04-25, Gmane 49819](https://marc.info/?l=openbsd-tech&m=146160218807952)), and a
  test of the new file first ([tech@ 2016-04-26, Gmane 49848](https://marc.info/?l=openbsd-tech&m=146167252628767); [5c3fc97913](https://github.com/openbsd/src/commit/5c3fc979130f365c611aa0f43c2dc23a6cd71501) (2016-04-26)).
- **Leave a supported way to customise.** Relinking the kernel at each boot
  discards edits made with config(8). Four years after it began, such edits
  got a file that is applied after each relink, `/etc/bsd.re-config`
  ([tech@ 2021-08-24, Gmane 83942](https://marc.info/?l=openbsd-tech&m=162980611220185), 2021; [ce828c7734](https://github.com/openbsd/src/commit/ce828c7734ac54dd12c5724600fd65703f1f28be) (2021-09-13)).
- **Other checks must learn the change.** After each reboot the nightly security
  report complained that ssh-agent, a setgid program, had changed, because it
  is relinked ([tech@ 2024-06-04, Gmane 98543](https://marc.info/?l=openbsd-tech&m=171755196206625), 2024). It is now silent about relinked files: "the
  script should be completely silent about normal things" ([tech@ 2024-06-09, Gmane 98615](https://marc.info/?l=openbsd-tech&m=171795059806925);
  [c5d0954bd6](https://github.com/openbsd/src/commit/c5d0954bd6baeddabc855fdc7c3cecbb70a4d570) (2024-06-09)).

### Mistakes found in them

- **Saving one random byte** ([tech@ 2018-01-17, Gmane 62617](https://marc.info/?l=openbsd-tech&m=151619758004460), 2018). An outsider showed that two
  choices in malloc used the same random byte. First answer: "The correlation
  does not hurt" ([tech@ 2018-01-17, Gmane 62620](https://marc.info/?l=openbsd-tech&m=151620992609156)). The outsider then worked out that a certain page
  could be filled in only 4 of 24 possible orders, and the maintainer wrote "at
  last I see your point" ([tech@ 2018-01-18, Gmane 62629](https://marc.info/?l=openbsd-tech&m=151627356928043)). Fix, with a second random byte:
  [727b47853a](https://github.com/openbsd/src/commit/727b47853a4df1f9473506558d7ed9fb8f703924) (2018-01-18).
- **Fixed addresses undo randomisation** ([tech@ 2015-01-14, Gmane 40517](https://marc.info/?l=openbsd-tech&m=142124702819328), 2015). A structure at a
  known place held stack pointers. Fix: [a78264c4e9](https://github.com/openbsd/src/commit/a78264c4e9c84e56b13e967228e9e8fcf5e087ff) (2015-01-20). Progress had been slow,
  Unangst wrote, partly because programs had relied on the old constant
  ([tech@ 2015-01-14, Gmane 40524](https://marc.info/?l=openbsd-tech&m=142126701426780)).
- **A report that was right in the end** ([tech@ 2025-02-23, Gmane 102087](https://marc.info/?l=openbsd-tech&m=174032529201348), 2025). An outside reader
  saw that several threads calling pinsyscalls(2) at once could leak kernel
  memory. Fixed the next day: [b4359f85f6](https://github.com/openbsd/src/commit/b4359f85f619cff3785d5b633f569ccbfc6db376) (2025-02-24). The reader also said the table
  needs memory ordering and suggested allowing the call only in a process with
  one thread. De Raadt disagreed: "Words are not code" ([tech@ 2025-02-23, Gmane 102102](https://marc.info/?l=openbsd-tech&m=174035307213464)). A week
  later Kettenis agreed there was a race, though only for a hand-made loader
  ([tech@ 2025-03-02, Gmane 102206](https://marc.info/?l=openbsd-tech&m=174095089832204)). Since April 2025 the call is refused in a threaded process:
  [2dd7be35e1](https://github.com/openbsd/src/commit/2dd7be35e1375a4c66ca190457f5bf1851d8df81) (2025-04-06).
- **Permanent rules need their exceptions first** ([tech@ 2022-09-01, Gmane 90173](https://marc.info/?l=openbsd-tech&m=166203784715942), 2022). Making
  mappings immutable met linker output that was not page-aligned
  ([tech@ 2022-09-10, Gmane 90396](https://marc.info/?l=openbsd-tech&m=166283560906808)) and malloc's own protected page, which is made on demand
  ([tech@ 2022-09-04, Gmane 90300](https://marc.info/?l=openbsd-tech&m=166228050230167)). The kernel part ([8c7187e8f9](https://github.com/openbsd/src/commit/8c7187e8f9910ee01579e69c0d0a30f2bd8a8769) (2022-10-07)) came two months before the
  loader part ([9ba2c65f00](https://github.com/openbsd/src/commit/9ba2c65f00ed07a3f3367ffa7061b2f43f010a11) (2022-12-04)).
- **A bug can change the allocator.** After a double free in sshd, malloc's
  size classes were made finer, so that a freed chunk is less likely to come
  back as something else ([tech@ 2023-02-23, Gmane 92806](https://marc.info/?l=openbsd-tech&m=167715187212393), 2023). Testing found two programs that
  ran out of memory because of a bug in the new code ([tech@ 2023-03-01, Gmane 92855](https://marc.info/?l=openbsd-tech&m=167765597815789), [tech@ 2023-03-01, Gmane 92856](https://marc.info/?l=openbsd-tech&m=167765642516096)).
  That was fixed, and the change still waited for the next release cycle, to
  get long testing ([tech@ 2023-03-07, Gmane 92938](https://marc.info/?l=openbsd-tech&m=167820528102407); [d7c8d7e792](https://github.com/openbsd/src/commit/d7c8d7e7923deed51c1a4c7b1e43fc4ecab850d7) (2023-03-25)).
- **Cost decides the default** ([tech@ 2017-09-27, Gmane 60418](https://marc.info/?l=openbsd-tech&m=150653143230636), 2017). De Raadt on new malloc
  checks: cheap ones can be on for everyone, the others belong behind an
  option.

## 3. Privilege tools and secrets

- **doas stays small by refusing.** Refused: a built-in rule when the
  configuration is broken, since that can grant more than the rules do
  ([tech@ 2015-07-20, Gmane 43135](https://marc.info/?l=openbsd-tech&m=143740325908850), 2015); letting the user pick the authentication method, while
  letting the administrator restrict it was accepted ([tech@ 2015-08-27, Gmane 43714](https://marc.info/?l=openbsd-tech&m=144069321522481), 2015;
  [52811e73f5](https://github.com/openbsd/src/commit/52811e73f5b6b60ed304dd8edb2dbd26050fc889) (2015-08-27)); include files, because "One file exposes the entire policy"
  ([tech@ 2024-11-29, Gmane 100835](https://marc.info/?l=openbsd-tech&m=173289662302290), 2024).
- **A password timeout took a second design.** The first patch, in July 2015,
  kept its timestamp in /tmp, where any user could create it ([tech@ 2015-07-27, Gmane 43280](https://marc.info/?l=openbsd-tech&m=143799172920839),
  [tech@ 2015-07-27, Gmane 43281](https://marc.info/?l=openbsd-tech&m=143799250221048)), and was turned down ([tech@ 2015-07-27, Gmane 43292](https://marc.info/?l=openbsd-tech&m=143801551029792)). The feature came in September
  2016 with the state held in the kernel's terminal driver: [0a39d05f91](https://github.com/openbsd/src/commit/0a39d05f91f952d2642cc6dd87f7a7f4e37bf39c) (2016-09-02).
- **Giving up privilege on a terminal is unsafe** ([tech@ 2016-10-01, Gmane 53463](https://marc.info/?l=openbsd-tech&m=147534875303602), 2016). A command
  run as a lesser user through su or doas keeps the terminal and can type into
  the root shell. De Raadt: de-escalation on a tty "has always been unsafe";
  do it without access to one ([tech@ 2016-10-01, Gmane 53464](https://marc.info/?l=openbsd-tech&m=147535890505310)). Unangst drafted an option to detach
  ([tech@ 2016-10-03, Gmane 53502](https://marc.info/?l=openbsd-tech&m=147551197002692)); de Raadt saw no way to use it correctly ([tech@ 2016-10-03, Gmane 53503](https://marc.info/?l=openbsd-tech&m=147551215802732)), and it was
  not committed.
- **One shared low-privilege user is not separation** ([tech@ 2006-03-06, Gmane 10200](https://marc.info/?l=openbsd-tech&m=114167987804517), 2006). A patch
  let ping drop to the user "nobody". De Raadt: every account has some
  privilege, and two programs under the same one can "play with each other"
  ([tech@ 2006-03-06, Gmane 10213](https://marc.info/?l=openbsd-tech&m=114168448504595)).
- **One switch for each window into the kernel** ([tech@ 2020-01-22, Gmane 74033](https://marc.info/?l=openbsd-tech&m=157970245115373), 2020). Tracing
  was to share the switch for kernel memory. Todd Miller said this would make
  administrators open both ([tech@ 2020-01-22, Gmane 74039](https://marc.info/?l=openbsd-tech&m=157971141118228)), and it got its own:
  [c4318b7540](https://github.com/openbsd/src/commit/c4318b7540a1c4c503732a1e40da9aaf95e3d46b) (2020-01-24).
- **The agent socket in /tmp** ([tech@ 2025-04-23, Gmane 102746](https://marc.info/?l=openbsd-tech&m=174539905202698), 2025). Browsers confined with
  unveil may still use /tmp, so a broken browser could use the keys in
  ssh-agent. The first answer was sceptical ([tech@ 2025-04-29, Gmane 102841](https://marc.info/?l=openbsd-tech&m=174593423225622)); another developer
  then described the attack step by step ([tech@ 2025-04-29, Gmane 102849](https://marc.info/?l=openbsd-tech&m=174594033430592)). Twelve days after the
  report the sockets moved to the home directory: [d4b1e4e435](https://github.com/openbsd/src/commit/d4b1e4e43519bb88cedcd202a7c7638111275be9) (2025-05-05).
- **Secrets in the system log** ([tech@ 2025-08-13, Gmane 104858](https://marc.info/?l=openbsd-tech&m=175504323010440), 2025). The YubiKey login program
  wrote its secrets to syslog. Fix: [7505b8f164](https://github.com/openbsd/src/commit/7505b8f164cfc9a7c3af1e7c4364aa12253c08da) (2025-08-14).
- **Defaults: the password was easy, the algorithm was not** ([tech@ 2021-06-14, Gmane 82989](https://marc.info/?l=openbsd-tech&m=162367183000669),
  2021). Removing snmpd's well-known community names went through
  ([c92471afbd](https://github.com/openbsd/src/commit/c92471afbdc490ed88a6a702556e7899e9c4b54e) (2021-06-20)). A stronger default hash, committed the same day, was taken
  back seven weeks later: much other software did not support it
  ([tech@ 2021-08-05, Gmane 83738](https://marc.info/?l=openbsd-tech&m=162815241628741)), and the old one is still safe in this use ([tech@ 2021-08-06, Gmane 83750](https://marc.info/?l=openbsd-tech&m=162825982521384);
  [808130e6d3](https://github.com/openbsd/src/commit/808130e6d34a3e15b8c9e58ac4fe8b7e7b7d8700) (2021-08-08)).
- **Take away what nobody needs** ([tech@ 2024-01-29, Gmane 96901](https://marc.info/?l=openbsd-tech&m=170656626022919), 2024). root's `.forward` file can
  no longer start a command or name a file, and mail for root is delivered
  only to its mailbox. The author believes this would have stopped an earlier
  root exploit ([03e780bb85](https://github.com/openbsd/src/commit/03e780bb85dd986ebd9fbd8799d27f3e6534f196) (2024-02-02)).
- **A root job must not trust file attributes** ([tech@ 2025-06-22, Gmane 104014](https://marc.info/?l=openbsd-tech&m=175057795324751), 2025). A user
  could set a file's time far in the future, and a backup by root stopped
  there without a message. Fix: [f043eea374](https://github.com/openbsd/src/commit/f043eea3749834239853e3a7bc944f2510dbd6ab) (2025-06-29).

## 4. Updates and signing

- **No chain of trust, on purpose** ([tech@ 2014-01-17, Gmane 34836](https://marc.info/?l=openbsd-tech&m=138995804401148), January 2014). "you keep
  complete control on the sources YOU trust": only the keys in `/etc/signify`
  count. The plan was to ship the keys of the next release inside the present
  one ([tech@ 2014-01-22, Gmane 34967](https://marc.info/?l=openbsd-tech&m=139039015109034)), and the 8.0 tree does hold those for 8.1. The first key
  still has to come from somewhere the user trusts.
- **What cannot be verified is labelled so** ([tech@ 2014-01-07, Gmane 34721](https://marc.info/?l=openbsd-tech&m=138910598106840), 2014). The comment in
  a key or signature file must begin with "untrusted comment", and signify
  enforces it: [1c9c770c24](https://github.com/openbsd/src/commit/1c9c770c24ae26e676cb8e4b84df30ee11eab387) (2014-01-08). A later request to make the line optional was
  refused: "This is a subsystem where strictness is is a good thing"
  ([tech@ 2016-10-11, Gmane 53722](https://marc.info/?l=openbsd-tech&m=147621598123278), 2016).
- **A signed list does not make a set of files consistent** ([tech@ 2024-05-02, Gmane 98094](https://marc.info/?l=openbsd-tech&m=171465828030264), May
  2024). Stuart Henderson checked a snapshot daily and saw two mismatches in a
  month ([tech@ 2024-05-03, Gmane 98115](https://marc.info/?l=openbsd-tech&m=171472827003168)). De Raadt ruled out the push of the base files and named
  the mirrors and caches, and the X sets, which are handled separately:
  "Regardless you can *still lose*, unless we put all of OpenBSD into 1 file"
  ([tech@ 2024-05-03, Gmane 98116](https://marc.info/?l=openbsd-tech&m=171473134305497)). Nothing can guarantee that several files change together
  ([tech@ 2024-05-03, Gmane 98121](https://marc.info/?l=openbsd-tech&m=171474155511544)).
- **"Is there anything new?" needs a sound answer** ([tech@ 2019-04-27, Gmane 69928](https://marc.info/?l=openbsd-tech&m=155637251521291), 2019).
  Comparing version strings was refused because they are arbitrary
  ([tech@ 2019-04-27, Gmane 69939](https://marc.info/?l=openbsd-tech&m=155639511227328)). The upgrader compares the signed list with the one the
  installer kept: [c52060daed](https://github.com/openbsd/src/commit/c52060daed5365d260d6c2371065647d1ad340d8) (2019-05-03).
- **No timeout, no update** ([tech@ 2026-02-21, Gmane 106983](https://marc.info/?l=openbsd-tech&m=177166321914419), 2026). A monitoring system that ran
  the check for patches on many machines got stuck for as long as the mirror
  did not answer. Henderson: a connection timeout covers
  "about a quarter of the problem", since name lookup and stalled transfers are
  not included ([tech@ 2026-04-10, Gmane 107695](https://marc.info/?l=openbsd-tech&m=177581376431548)). De Raadt suggested one limit for the whole run
  ([tech@ 2026-04-10, Gmane 107699](https://marc.info/?l=openbsd-tech&m=177583631015740)). No fix is in the clone.
- **Change a signed format in three steps** ([tech@ 2026-10-27, Gmane 110323](https://marc.info/?l=openbsd-tech&m=179310305892294), October 2026). Accept
  the new field, then write it, then require it. The first step is in:
  [c1b1467dbe](https://github.com/openbsd/src/commit/c1b1467dbec4181a031165984ed2b7a4b8831dfc) (2026-10-31). It closes a hole that is not known to exist yet.
- **Several hashes protect only if all are checked** ([tech@ 2006-08-24, Gmane 11495](https://marc.info/?l=openbsd-tech&m=115644349824090), 2006). The
  ports system stopped at the first one that matched ([tech@ 2006-08-25, Gmane 11508](https://marc.info/?l=openbsd-tech&m=115651479609792)).

## 5. Making the kernel parallel

From 2018 on, much of the list is about taking work out from under the one big
kernel lock. Most of the memory errors read in this part came from that.

- **Unlocking one side breaks the other** ([tech@ 2021-06-16, Gmane 83051](https://marc.info/?l=openbsd-tech&m=162387400623163), 2021). The key socket was
  unlocked; the crypto code it shares relied on the same lock and used a freed
  session. The lock was put back at the border: [b7be02dc39](https://github.com/openbsd/src/commit/b7be02dc3945b7da7398b50fcbe334c0c2f5ab24) (2021-06-18).
- **Replace shared objects, do not edit them** ([tech@ 2018-06-19, Gmane 64909](https://marc.info/?l=openbsd-tech&m=152940556422229), 2018). One ioctl
  changed an open file's private data while other users could hold the same
  object. Mark Kettenis asked for a new object to be swapped in instead
  ([tech@ 2018-06-19, Gmane 64911](https://marc.info/?l=openbsd-tech&m=152941376224783)), and noted that the old way let one process change what another's
  descriptor meant ([tech@ 2018-06-19, Gmane 64915](https://marc.info/?l=openbsd-tech&m=152941930126731)). Fix: [4e13440d1c](https://github.com/openbsd/src/commit/4e13440d1c69a1e95d8fa2679ca8e517b9d739eb) (2018-07-03).
- **Look it up, or count it?** ([tech@ 2020-06-24, Gmane 76977](https://marc.info/?l=openbsd-tech&m=159300804303997), 2020). Network sessions held a
  pointer to an interface that could go away. Martin Pieuchot wanted a number
  that is looked up each time, because missing counts are hard to find
  ([tech@ 2020-06-28, Gmane 77110](https://marc.info/?l=openbsd-tech&m=159333777828411)). The code stores the number: [002baba071](https://github.com/openbsd/src/commit/002baba071ba2854f4866fb27d115a06c1aed7c5) (2020-07-17). For IPsec the count
  was chosen instead ([tech@ 2021-11-13, Gmane 85349](https://marc.info/?l=openbsd-tech&m=163682516129548), 2021). An outside tester kept finding
  crashes for more than a week, and the delete had to be made to run only once
  ([tech@ 2021-11-23, Gmane 85573](https://marc.info/?l=openbsd-tech&m=163768069709683)): [4b0e5db302](https://github.com/openbsd/src/commit/4b0e5db302209284feee6c09c003f585d1261f04) (2021-11-25).
- **Do we need the queue at all?** ([tech@ 2020-07-29, Gmane 77742](https://marc.info/?l=openbsd-tech&m=159605321010053), 2020). Queued packets held a
  pointer to a session that could be freed. Dropping the queue removed the
  bug: [53c2c62e29](https://github.com/openbsd/src/commit/53c2c62e296afa0436e2246701871b4a2aa93a15) (2020-08-04).
- **Fix the cause, not the place it crashed.** A crash in packet capture was
  first met with more locking ([tech@ 2025-06-12, Gmane 103816](https://marc.info/?l=openbsd-tech&m=174975098830816), 2025). The cause was that shutdown
  waited for one queue of an interface that now had several ([tech@ 2025-06-13, Gmane 103829](https://marc.info/?l=openbsd-tech&m=174978687122845);
  [b64faffc36](https://github.com/openbsd/src/commit/b64faffc361671dfd99e5b8e76921bde4882f2c3) (2025-06-14)). In the iSCSI daemon a guard around a double free was
  replaced by a rewrite of who owns the event ([tech@ 2024-12-31, Gmane 101340](https://marc.info/?l=openbsd-tech&m=173563427710933), [tech@ 2025-01-15, Gmane 101598](https://marc.info/?l=openbsd-tech&m=173694860931346);
  [0908bd101b](https://github.com/openbsd/src/commit/0908bd101bbf233d53924212f3ce30875a921414) (2025-01-22)).
- **Quick fixes bring the next bug.** A fix for a socket leak caused a use
  after free the day after ([tech@ 2025-06-12, Gmane 103818](https://marc.info/?l=openbsd-tech&m=174975331732122), 2025; [6bb594b93b](https://github.com/openbsd/src/commit/6bb594b93bf9bbe9bfd849ce7a781904a73706f2) (2025-06-12)). Another was
  committed before the review ended, and the author then named a further race ([tech@ 2023-12-19, Gmane 96320](https://marc.info/?l=openbsd-tech&m=170300037803368), 2023).
- **The bug was in the counter's own tracing** ([tech@ 2026-02-08, Gmane 106814](https://marc.info/?l=openbsd-tech&m=177056759123107), 2026). In a long
  thread about packet buffers, an experimental patch crashed only while btrace
  was running. The release of a reference read the object's trace number after
  giving the object up ([tech@ 2026-06-11, Gmane 108539](https://marc.info/?l=openbsd-tech&m=178117831584949); [d92f77debe](https://github.com/openbsd/src/commit/d92f77debe97435afd2c2424fd483ba484071ec9) (2026-06-16)).
- **An "ok" withdrawn** ([tech@ 2025-11-24, Gmane 106015](https://marc.info/?l=openbsd-tech&m=176396102616039), 2025). A lock was to go because the check
  it protects was only a best effort. Vitaliy Makkoveev agreed ([tech@ 2025-11-24, Gmane 106024](https://marc.info/?l=openbsd-tech&m=176400905322652)),
  then saw that the table being read can be freed when it grows ([tech@ 2025-11-24, Gmane 106026](https://marc.info/?l=openbsd-tech&m=176400990623506)).
  Visa Hankala had wanted to keep the lock from the start ([tech@ 2025-11-24, Gmane 106025](https://marc.info/?l=openbsd-tech&m=176400937322943)).

## 6. The hypervisor boundary

- **One process for each device** ([tech@ 2018-10-05, Gmane 66859](https://marc.info/?l=openbsd-tech&m=153874026009504), 2018). An outside developer
  proposed it. Mike Larkin wanted a crash to stop the guest so that the bug is
  found, and saw no compelling reason ([tech@ 2018-10-17, Gmane 67009](https://marc.info/?l=openbsd-tech&m=153981035616963)). In 2023 the block
  and network devices did move to processes of their own, each with a narrow
  pledge. The first reason given was to isolate "common exploit targets"
  ([tech@ 2023-04-25, Gmane 93461](https://marc.info/?l=openbsd-tech&m=168243643300774); [3481ecdf8a](https://github.com/openbsd/src/commit/3481ecdf8ae5fe371caac941fc1b4901598312ae) (2023-04-27)).
- **Every value a guest can set is input** ([tech@ 2018-10-03, Gmane 66825](https://marc.info/?l=openbsd-tech&m=153859208330861), 2018). A slow serial
  speed chosen in the guest made the host process divide by zero. Fix:
  [43965b22d3](https://github.com/openbsd/src/commit/43965b22d3b9b7082d2374332c6931e6a99cc2cd) (2018-10-03).
- **List what is known to work** ([tech@ 2023-01-07, Gmane 92311](https://marc.info/?l=openbsd-tech&m=167311825000694), 2023). New Intel instructions
  reached guests because the host hid only features known to be bad. Philip
  Guenther called that generally unsafe and suggested the opposite ([tech@ 2023-01-08, Gmane 92316](https://marc.info/?l=openbsd-tech&m=167320388928722)), and it
  went in that way for this group of features: [c2cbc5b2d8](https://github.com/openbsd/src/commit/c2cbc5b2d858c1549980a6bf2d5f58efa041f1e2) (2023-01-10). Larkin noted
  that hiding a feature only tells the guest not to use it ([tech@ 2023-01-10, Gmane 92340](https://marc.info/?l=openbsd-tech&m=167337600625739)).
- **The host decides the memory layout** ([tech@ 2025-04-14, Gmane 102660](https://marc.info/?l=openbsd-tech&m=174467611406435), 2025). The process that
  runs a guest no longer dictates where guest memory goes, and the mappings
  are fixed once made ([tech@ 2025-04-25, Gmane 102791](https://marc.info/?l=openbsd-tech&m=174560049426118); [bde04a5b5e](https://github.com/openbsd/src/commit/bde04a5b5e211fdc984547b13a749a6a425c4db3) (2025-05-20)).
- **A narrow door to special hardware** ([tech@ 2024-08-28, Gmane 99647](https://marc.info/?l=openbsd-tech&m=172485479516044), 2024). Access to AMD's
  security processor was tied to the "vmm" promise, cut down to the calls
  that are needed ([tech@ 2024-08-28, Gmane 99649](https://marc.info/?l=openbsd-tech&m=172485725717670)): [89961ef822](https://github.com/openbsd/src/commit/89961ef822f46fd1b89b81a6b259840d9d8ab6d0) (2024-09-01).
- **Guests that do not trust the host** ([tech@ 2025-07-21, Gmane 104478](https://marc.info/?l=openbsd-tech&m=175310663311121), 2025). For encrypted
  guests a first patch let only listed drivers attach. De Raadt called it ugly
  ([tech@ 2025-07-21, Gmane 104479](https://marc.info/?l=openbsd-tech&m=175310698611389)), Dave Voutila found filtering in the guest backwards
  ([tech@ 2025-07-21, Gmane 104482](https://marc.info/?l=openbsd-tech&m=175311051913818)), and it was withdrawn ([tech@ 2025-07-22, Gmane 104490](https://marc.info/?l=openbsd-tech&m=175317473014789)). A second one put a flag on
  each driver ([tech@ 2025-08-02, Gmane 104687](https://marc.info/?l=openbsd-tech&m=175416733307330)). De Raadt asked why ACPI and its tables were trusted
  ([tech@ 2025-08-02, Gmane 104689](https://marc.info/?l=openbsd-tech&m=175416785107493)). Alexander Bluhm answered that it is far from secure, but cuts
  500 drivers to 22 ([tech@ 2025-08-03, Gmane 104695](https://marc.info/?l=openbsd-tech&m=175418100412770)). That version went in: [38262f8d2e](https://github.com/openbsd/src/commit/38262f8d2e58417b518fa8857f84685b48ff95b6) (2025-09-16).
- **A base image nobody may write** ([tech@ 2021-03-10, Gmane 81212](https://marc.info/?l=openbsd-tech&m=161538536714436), 2021). Many guests shared one
  base disk while a guest ran on the base itself. Their file systems broke, and
  it took twelve days until someone asked the right question ([tech@ 2021-03-22, Gmane 81444](https://marc.info/?l=openbsd-tech&m=161641710107242)). The
  rule stood in a commit message ([tech@ 2021-03-22, Gmane 81446](https://marc.info/?l=openbsd-tech&m=161641973008829)).

## 7. Daemons and hostile input

- **A right report without an answer** ([tech@ 2019-08-14, Gmane 71629](https://marc.info/?l=openbsd-tech&m=156576047712894), 2019). A reader saw that
  relayd acts on a header before joining its continuation line, so that relayd
  and the server behind it can disagree about where a request ends. A patch
  followed ([tech@ 2019-08-19, Gmane 71695](https://marc.info/?l=openbsd-tech&m=156624417122332)). No reply is in the mirror. The same kind of fix went in
  four years later, for another reporter: [eefb3de579](https://github.com/openbsd/src/commit/eefb3de5799409f8689b849d8a069ad293a002c0) (2023-11-29).
- **Strict parsing met real mail** ([tech@ 2023-12-20, Gmane 96330](https://marc.info/?l=openbsd-tech&m=170306668710940), December 2023). After the SMTP
  smuggling papers, a patch refused bare line feeds. Gilles Chehade recalled
  that strictness had broken old clients before ([tech@ 2023-12-21, Gmane 96344](https://marc.info/?l=openbsd-tech&m=170314894025609)). The author
  withdrew it a month later when real mail was refused ([tech@ 2024-01-24, Gmane 96828](https://marc.info/?l=openbsd-tech&m=170609184118133)).
- **Fix the parser, not its caller** ([tech@ 2023-11-30, Gmane 96085](https://marc.info/?l=openbsd-tech&m=170137164602904), 2023). smtpd took a first line
  that began with a space and held a colon for a header of its own. The first
  patch closed the connection; the second corrected the state machine
  ([tech@ 2023-12-02, Gmane 96127](https://marc.info/?l=openbsd-tech&m=170151356432487); [a5bc80fb5b](https://github.com/openbsd/src/commit/a5bc80fb5b01fd00243844063b729cef2049cee2) (2023-12-05)).
- **A state table for bad traffic** ([tech@ 2012-01-12, Gmane 27676](https://marc.info/?l=openbsd-tech&m=132633764929391), 2012). A standard asks
  firewalls to remember overlapping fragments so that later ones are dropped
  too. That memory can be filled by an attacker ([tech@ 2012-01-13, Gmane 27698](https://marc.info/?l=openbsd-tech&m=132648057404633)). The state was
  removed: [cd45765685](https://github.com/openbsd/src/commit/cd457656856485c785ade8c07adffa56398e5c6a) (2012-01-23).
- **A protection that waits for quiet** ([tech@ 2016-03-19, Gmane 49006](https://marc.info/?l=openbsd-tech&m=145842376604042), 2016). The cache of
  half-open TCP connections changed its secret only when empty, so an attacker
  could prevent the change with a trickle of packets. There are now two caches
  that swap roles after 100,000 uses, once the idle one is empty:
  [8b71aa9180](https://github.com/openbsd/src/commit/8b71aa9180bb83952b5b17e72f20582d4c6f2fc0) (2016-03-27).
- **Another layer does it, except where it does not run** ([tech@ 2013-10-18, Gmane 33828](https://marc.info/?l=openbsd-tech&m=138212194104611), 2013). A
  check was removed from the network stack because the packet filter has it.
  Some routers run without the filter. The check came back a month later, and
  the author said one day on the list had not been enough ([tech@ 2013-11-15, Gmane 34110](https://marc.info/?l=openbsd-tech&m=138447396507077);
  [642d98a253](https://github.com/openbsd/src/commit/642d98a2535c098183d89609f1b991eecc85c2a4) (2013-11-15)).
- **Remove the feature** ([tech@ 2016-02-12, Gmane 48176](https://marc.info/?l=openbsd-tech&m=145530678624300), 2016). An overflow check was hard to write
  correctly. NetBSD had removed the whole interface as one that could never
  have worked ([tech@ 2016-02-17, Gmane 48227](https://marc.info/?l=openbsd-tech&m=145573804925930)), and nothing in the base system used it
  ([tech@ 2016-02-27, Gmane 48370](https://marc.info/?l=openbsd-tech&m=145659455117595)). It went: [f487585d71](https://github.com/openbsd/src/commit/f487585d711456156cf95432fac5a11ff78440c8) (2016-02-28).

## 8. Handling reports, patches and people

- **Commit at once, or coordinate** ([tech@ 2014-06-05, Gmane 36957](https://marc.info/?l=openbsd-tech&m=140199655122732), June 2014). When OpenSSL
  published several flaws, LibreSSL had no warning. De Raadt described two
  customs: commit a fix as soon as it is known good, or agree a date; the
  second should not leave part of the community out. The host of the private
  vendor list answered that not being a member was no reason for OpenSSL not
  to tell LibreSSL directly ([tech@ 2014-06-07, Gmane 37007](https://marc.info/?l=openbsd-tech&m=140211053427969)).
- **An accusation is a reason to audit, not a verdict** (December 2010). De
  Raadt made public a claim that back doors had been put into the IPsec code;
  the first mail is not in the mirror, the thread after it is ([tech@ 2010-12-15, Gmane 22579](https://marc.info/?l=openbsd-tech&m=129244175118705)). At
  least ten people studied the code. A week later de Raadt thought that such
  code was probably written but did not believe it reached the tree
  ([tech@ 2010-12-21, Gmane 22727](https://marc.info/?l=openbsd-tech&m=129296046123471)). The search did find a weakness that had been fixed in the
  software path in 2002 ([df8457d245](https://github.com/openbsd/src/commit/df8457d2455823d7b62ccdefb2afae649be0a4d4) (2002-03-19)) and never in the hardware drivers:
  [0c4448d4f5](https://github.com/openbsd/src/commit/0c4448d4f521013698164f4dab22f2f76d0d71d2) (2010-12-15).
- **A fix too large to ship** ([tech@ 2015-03-04, Gmane 41098](https://marc.info/?l=openbsd-tech&m=142550717031179), March 2015). The comparison between
  FreeType's corrected release and the one in the stable release was about
  62,000 lines long, and the library's new major version would have meant
  rebuilding every program that uses it ([tech@ 2015-03-05, Gmane 41111](https://marc.info/?l=openbsd-tech&m=142557828120091)). A reader pointed out that
  Ubuntu's set of patches was about 5,300 lines ([tech@ 2015-03-09, Gmane 41152](https://marc.info/?l=openbsd-tech&m=142590392130244)), and a developer
  offered to prepare something ([tech@ 2015-03-10, Gmane 41163](https://marc.info/?l=openbsd-tech&m=142602245705029)). The thread ends there.
- **A fix is not done at the library** ([tech@ 2015-10-15, Gmane 44877](https://marc.info/?l=openbsd-tech&m=144495690428445), October 2015). Programs
  linked statically with it had to be rebuilt, and someone had to know which
  ([tech@ 2015-10-16, Gmane 44908](https://marc.info/?l=openbsd-tech&m=144500730409679)).
- **Losing a reporter** ([tech@ 2015-07-21, Gmane 43170](https://marc.info/?l=openbsd-tech&m=143747116125896), July 2015). Someone who had found many
  kernel bugs with a scanner of their own said this would be the last. The
  thread turned into demands that the scanner be published.
- **Machine-made checks** ([tech@ 2024-06-11, Gmane 98632](https://marc.info/?l=openbsd-tech&m=171810103406609), June 2024). A language model added
  thousands of checks to the network code. The objections: impossible to
  review ([tech@ 2024-06-11, Gmane 98638](https://marc.info/?l=openbsd-tech&m=171810704411751)), will not scale ([tech@ 2024-06-12, Gmane 98664](https://marc.info/?l=openbsd-tech&m=171817212419752)), complex software has to stay
  comprehensible to people ([tech@ 2024-06-12, Gmane 98665](https://marc.info/?l=openbsd-tech&m=171817275920057)), and training data can be poisoned
  ([tech@ 2024-06-12, Gmane 98670](https://marc.info/?l=openbsd-tech&m=171819341300664)). The author warned that it might not be safer
  ([tech@ 2024-06-11, Gmane 98636](https://marc.info/?l=openbsd-tech&m=171810235907608)).
- **Machine-made code: the rule and its reason** ([tech@ 2026-03-21, Gmane 107375](https://marc.info/?l=openbsd-tech&m=177410629629774), [tech@ 2026-03-21, Gmane 107388](https://marc.info/?l=openbsd-tech&m=177411620801633),
  March 2026). Otto Moerbeek: contributions made by AI, even partly, "are not
  acceptable to the project". De Raadt's reason is the origin, not the
  quality: a copyright notice is "a legal statement that this is a new work by
  a human creator. But a human creator didn't do this", so "the chances of us
  accepting such new code with such a suspicious Copyright situation is zero".
  This is the original of the statement that
  [plan 24](../plans/24-vulnerability-response.md) quotes; the plan cites this message.
- **Who is trusted has to be written down** ([tech@ 2022-03-25, Gmane 87476](https://marc.info/?l=openbsd-tech&m=164822554317438), March 2022). A Xen
  developer asked whether bugs a hostile backend can use count as security
  bugs. The views differed and no manual text followed in the thread.

## Suggestions for the plans (none decided)

1. **Decide early whether a restriction survives exec.** OpenBSD found that
   unveil could not do so without being weakened, because the caller cannot
   know what the next program needs. A cell boundary that has to hold for
   arbitrary programs must come from something other than unveil.
2. **Do not widen a shared grant for one program.** Split the program or do the
   step first. Keep a list of who holds each grant.
3. **Give each mechanism its own flags and refuse what is unknown.** Section 1,
   unveil and chmod.
4. **Put the limit on the descriptor, not on the call.** If the directory lock
   is committed upstream, look at it for cells.
5. **Make refusals visible**, at least in accounting.
6. **Test the shutdown, the interactive and the unusual modes of every confined
   program.**
7. **Give a hardening step its roll-out plan**: find out who breaks, allow a
   named exception, remove it later.
8. **An updater must treat a hash mismatch as normal**, retry, limit every
   wait, and say when it has not been able to update. One image per release
   avoids the problem of many files.
9. **Change signed formats in three steps**: accept, write, require.
10. **Take lock changes from upstream with their follow-up fixes.** In section
    5 the second fix often came within days.
11. **Answer outside reports even when they bring no proof.**
12. **Keep machine-made code out of anything offered to OpenBSD**, whatever its
    quality. This agrees with plan 24.

## Not covered

- 2,743 of the 3,107 marked threads, and all unmarked ones. Every topic here
  has more unread threads than read ones.
- The diffs themselves, except where a commit was compared.
- `misc@`, `ports@`, the commit list and the private lists.
- Whether a refused idea came back later, beyond the cases named.
- Severity: nothing was reproduced.
- Reports in recent threads for which no fix was found are left out here.
