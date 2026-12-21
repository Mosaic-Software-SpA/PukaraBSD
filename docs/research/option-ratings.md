# Option ratings: security, ease of implementation, ease of maintenance

This page rates every option of the third audit (`docs/plans/third-audit.md`) on three things:
- how secure the method is;
- how easy it was to implement;
- how easy it will be to maintain.

It adds to `docs/research/option-trials.md`, which holds the verdicts and the evidence behind them. The ratings were made on 6 December 2026.

There are 39 options under 15 decisions. Each option now has an `assessment.md` beside its test plan and results, under `docs/research/trials/<decision>/<option>/`. An assessment gives the three ratings and the evidence for each.

## What was done

**New runs.** When the first trials ended, eleven options had little or no run behind them. In this pass each was implemented, or finished, on its trial branch and run:
- six R11 items: debugger off, kernel files immutable, fail closed at boot, no wxallowed mount, the append-only refusal log, and a key for each purpose and release;
- R11, the loader verifies the kernel, option B (a signed list of kernels);
- R10 option 1, the approval half of the interim keys;
- R7 option 2, the packaged agents started inside a cell;
- desktop option 3, GNOME installed on the image;
- installer option 1, the hook in the installer.

What each run showed is under "What the new runs showed" below.

**The other 28 options** were rated from the evidence their trials already had; no new run was made for them. Six of them are policy options with nothing to build (R2, R3 and R9). They are rated by analysis, and their reasons say so.

**Nothing is merged.** Every change stays on its trial branch. The decisions stayed with the maintainer, who on 8 December 2026 decided twenty-one of the options: decisions BY to CS in `docs/plans/README.md`.

## The scales

Each rating runs from 1 (worst) to 5 (best).

**Security:** how well the method keeps the four invariants, and how well a run shows it.

| Rating | Meaning |
|---|---|
| 5 | Every test passed, attacks by root included, and no decisive test is missing |
| 4 | The decisive attacks were refused in a run; some tests were not run, or a gap remains that is not part of the method |
| 3 | The result rests partly on analysis, or there is one small weakness that can be fixed |
| 2 | An attack got through, and the fix is a change to the implementation |
| 1 | An attack gets through that the method allows by design |

**Ease of implementation:** what it took to make the option work in its trial.

| Rating | Meaning |
|---|---|
| 5 | Configuration or a few lines; worked on the first run |
| 4 | Small userland code (under 300 lines); one or two faults |
| 3 | Medium-sized code, or several rounds of fixes, or one small change to the kernel, loader or installer |
| 2 | Large, or a change to the kernel, loader or installer that took several rounds; parts do not work |
| 1 | The decisive part never ran |

**Ease of maintenance:** what one maintainer must carry at each release.

| Rating | Meaning |
|---|---|
| 5 | Nothing to carry |
| 4 | Own small files, with an automated test |
| 3 | Medium-sized own code; or a small patch to OpenBSD files that rarely change; or one manual step for each release or machine |
| 2 | A patch to OpenBSD files that change often (`/etc/rc`, the installer, the loader, the kernel's exec and memory paths); or a new key to guard; or manual work for each person or package |
| 1 | A large patch plus repeated manual work; or dependence on behaviour that is likely to change without notice |

No option has a security rating of 5. Each has at least one decisive test that was not run, most often because it needs real hardware.

The three ratings are not added into one score. Security comes first in this project: an option with a security rating of 1 or 2 is not chosen because it was easy to build.

## How the ratings were made comparable

The assessments were drafted by separate helper agents, each given the same brief and the scales above. I then checked every rating against the lines of evidence it cites. For the new runs I read each pass and fail in the raw guest output.

Different raters read the scales differently in five places. I settled each with a rule and changed the ratings that did not follow it:

| Rule | What it says |
|---|---|
| N1 | `rc.securelevel` is the site's own file, so a change to it counts as own code, not as a patch to OpenBSD |
| N2 | The release key already exists, so only a new key counts as "a key to guard" |
| N3 | An option that leaves the alpha as it is has an implementation rating of 5; what does not work counts under security |
| N4 | A change to `/etc/rc`, or dependence on the order of its steps, is rated 2 for maintenance when a test would catch a break: not 1 and not 3 |
| N5 | Where a method is safe only because nothing may be used meanwhile, its security rating is at most 3 |

The ratings changed in review:

| Option | Rating | From | To | Why |
|---|---|---|---|---|
| Installer option 2, the alpha as it is | implementation | 3 | 5 | N3 |
| Installer option 3, first-boot setup | maintenance | 1 | 2 | N4 |
| R4 option 2, two system partitions | maintenance | 2 | 3 | N1 and N2 |
| R4 option 3, flags on a subset | maintenance | 2 | 3 | N1 and N2 |
| R10 option 2, wait | security | 4 | 3 | N5 |
| R11 kernel files immutable | maintenance | 3 | 2 | N4 |
| R11 a key for each purpose and release | security | 4 | 3 | Its tests ran on the build host only, so part of the claim is analysis |
| R11 a key for each purpose and release | maintenance | 3 | 2 | It adds two new keys for each release |

Each changed assessment carries a line, under its table, that names the change and the rule.

## The ratings

Bold marks the recommended option. Under "R11, security items" each line is its own decision (adopt or not), so several are bold; some of them are recommended only with a change, which "What changes in the verdicts" names. For the loader neither option is bold: option B is ahead on what ran, and option A is the smaller change.

| Decision | Option | Security | Implementation | Maintenance |
|---|---|---|---|---|
| R1, the boot-test gate | **1, repair the gate** | 4 | 3 | 3 |
| R1, the boot-test gate | 2, leave it | 1 | 5 | 2 |
| R2, the fitness test | **1, a fitness test (wording B)** | 3 | 4 | 3 |
| R2, the fitness test | 2, a list of exceptions | 1 | 2 | 2 |
| R3, machine roles | **1, two roles** | 3 | 4 | 4 |
| R3, machine roles | 2, the desktop now | 1 | 2 | 2 |
| R4, the update path | **1, staged updates** | 4 | 3 | 2 |
| R4, the update path | 2, two system partitions | 4 | 2 | 3 |
| R4, the update path | 3, flags on a subset | 1 | 3 | 3 |
| R5, a person's own code | **1, a development cell** | 4 | 3 | 2 |
| R5, a person's own code | 2, approval on the host | 1 | 4 | 2 |
| R6, packages for cells | 1, a list made in advance | 1 | 3 | 3 |
| R6, packages for cells | **2, by approval, from the next boot** | 3 | 3 | 2 |
| R7, agent tooling | 1, packages and a Linux guest | 1 | 1 | 2 |
| R7, agent tooling | **2, packaged agents only** | 3 | 3 | 3 |
| R8, laptops | 1, hibernation and approved disks | 2 | 2 | 2 |
| R8, laptops | **2, the plan as written** | 3 | 3 | 3 |
| R9, scope | **1, cut** | 3 | 4 | 4 |
| R9, scope | 2, keep | 3 | 2 | 1 |
| R10, no budget | **1, interim keys** | 2 | 2 | 2 |
| R10, no budget | 2, wait | 3 | 5 | 4 |
| R11, security items | **privileged groups** | 4 | 3 | 3 |
| R11, security items | **verification cache** | 4 | 3 | 3 |
| R11, security items | **verification lock** | 4 | 4 | 3 |
| R11, security items | **debugger off** | 4 | 5 | 4 |
| R11, security items | **kernel files immutable** | 4 | 4 | 2 |
| R11, security items | **fail closed at boot** | 4 | 3 | 2 |
| R11, security items | **no wxallowed mount** | 3 | 5 | 3 |
| R11, security items | **append-only refusal log** | 2 | 4 | 3 |
| R11, security items | a key for each purpose and release | 3 | 4 | 2 |
| R11, the loader verifies the kernel | A, hashes in the loader | 3 | 2 | 2 |
| R11, the loader verifies the kernel | B, a signed list of kernels | 4 | 2 | 2 |
| R12, process | **model before code (TLA+)** | 4 | 3 | 3 |
| Desktop (6.3) | **1, labwc on Wayland** | 2 | 2 | 2 |
| Desktop (6.3) | 2, Xfce on X11 | 1 | 2 | 2 |
| Desktop (6.3) | 3, GNOME or KDE | 1 | 1 | 1 |
| Installer (section 7) | 1, a hook in the installer | 4 | 2 | 2 |
| Installer (section 7) | 2, the alpha as it is | 2 | 5 | 2 |
| Installer (section 7) | **3, first-boot setup** | 4 | 3 | 2 |

**Where the recommended option does not have the best numbers.**
- **R10.** "Wait" rates higher than the interim keys on all three. It is easy because nothing is built, and it is safe only because no machine may be used (rule N5); it has no end date. The interim keys stay recommended, after one change: protect the approvers' file (below).
- **R4.** Options 1 and 2 are level on security. Option 2 is a little easier to carry, because option 1 edits `/etc/rc`. Option 1 stays recommended because it alone passed the power-cut series.
- **R5 and R6, and installer option 2.** The easier option in each has a security rating of 1 or 2.
- **The installer.** Options 1 and 3 have the same security and maintenance ratings. Option 3 stays bold because it was easier to build; the recommendation adds option 1's set check to it (below).

## Ratings by decision, with reasons

The reason beside each rating is the one line from the option's `assessment.md`. "By analysis" means that no run stands behind the rating.

### R1, the boot-test gate

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, repair the gate** | **4.** The repaired gate failed all 8 injected regressions that ran; M6 not run; kernel rules 1, 6, 7 untestable | **3.** +361 −103 lines of own test code; a harness fault and a timed-out setup on the way | **3.** Medium-sized own test code, no OpenBSD patch; it is itself the automated test |
| 2, leave it | **1.** The unchanged gate exited 0 on 7 of 9 injected regressions; the method accepts that by design | **5.** Nothing to write: no code changed | **2.** A careful manual read of the details log after every run, which still misses some faults |

### R2, the fitness test

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, a fitness test (wording B)** | **3.** By analysis: wording B keeps the four invariants and passes G1 to G6; wording A fails five of six. | **4.** By analysis: 14 rows change, one new row (BY), two new lists in plan 01; no image change. | **3.** By analysis: the maintainer sets and keeps the daily-work list and budget, and tests each machine model. |
| 2, a list of exceptions | **1.** By analysis: BN names no rule that cannot be excepted, so an entry can break an invariant by design. | **2.** By analysis: BN must be widened first; 16 entries; ten need a per-machine approval that cannot be made today. | **2.** By analysis: entries grow with each laptop model, disk, tool and operation; nothing retires one. |

### R3, machine roles

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, two roles** | **3.** By analysis: the agent host keeps the four invariants; one recorded departure (approving desktops with software keys). | **4.** By analysis: 3 rows rewritten, 1 new row, a plan stub and a threat-model change; nothing in the image. | **4.** By analysis: one image and one package set until the desktop plan starts. |
| 2, the desktop now | **1.** By analysis: by design, browser JIT code runs on the host unchecked and DRM enters tier 1 without the fuzz gate. | **2.** By analysis: 8 plans amended, 14 rows or more; rests on an untested VT switch and a host class the kernel lacks. | **2.** By analysis: two package sets, the second following browser and office releases; DRM in the kernel. |

### R4, the update path

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, staged updates** | **4.** Every decisive attack by root was refused at boot; d10, K8 and the write-cache case not run; the boot-path gap is the alpha's | **3.** 674 image lines and 298 build lines; four runs, two tool bugs and several driver faults fixed | **2.** Inserts an apply step into OpenBSD's `/etc/rc` at each release, and a release key to guard |
| 2, two system partitions | **4.** Root wrote the inactive system but early boot refused to switch to it; several decisive variants not run | **2.** 436 image and 273 build lines; a power cut during staging still needs a manual fsck | **3.** Second 10.2 GB system and partitions on every machine, early-boot hook in `rc.securelevel`, a release key |
| 3, flags on a subset | **1.** By design the unflagged subset can be replaced by root (U3) and rolled back (U5b) | **3.** Small (160 image lines) but two rounds of fixes, and the U4 update step is blocked | **3.** Own small code, but changes `rc.securelevel` and guards a release key |

### R5, a person's own code

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, a development cell** | **4.** Every decisive attack run was refused; outbound, ktrace/F_SETOWN and pf at securelevel 2 not shown | **3.** 282 image lines, no OpenBSD patch, but several rounds of fixes; C5.4 and C5.7 fail | **2.** Own files only, but a cell to create for each person and a nopass doas rule to keep reviewed |
| 2, approval on the host | **1.** By design an approved interpreter runs anything (H4), and root swapped the key and approved itself (H5) | **4.** 151 image lines, userland only, one fix before it worked | **2.** An approval key to guard, and a signed approval plus a reboot for each change of each person |

### R6, packages for cells

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| 1, a list made in advance | **1.** By design root at securelevel 2 can install and run any listed interpreter without a reboot (K5) | **3.** 380 own lines, several rounds of fixes; K2, K8 and G1 never ran | **3.** List built by the release step, no key; removal of flagged packages is broken (K6a) |
| **2, by approval, from the next boot** | **3.** K1-K3 held with controls; K5 and the key-swap attack that broke R5 option 2 were not run | **3.** 405 own lines, worked in its first guest run, but the build took a second implementation round | **2.** A package key to guard, and an approval plus a reboot for each package request |

### R7, agent tooling

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| 1, packages and a Linux guest | **1.** The Linux guest loses every cell rule by design (analysis); unsigned code ran in a cell | **1.** The guest half is BLOCKED: vmm does not attach under QEMU's software emulation | **2.** Manual work per package (Codex carries 75 port patches) plus a guest image to keep |
| **2, packaged agents only** | **3.** Host refuses the agents and unsigned code; inside the cell unsigned code runs and world-readable host files are read. | **3.** About 750 lines of scripts; three rounds of fixes (X set, data limit, test capture). | **3.** No OpenBSD patch, but an extra X set, a maintenance-boot install per machine, and two fast-moving ports. |

### R8, laptops

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| 1, hibernation and approved disks | **2.** Image on disk is ciphertext and suspend is refused, but L2-R failed after resume | **2.** 402 lines of kernel patch; the approved-disk half (L4, L5) never ran | **2.** Kernel patch in spec_vnops.c, subr_disk.c, subr_suspend.c and acpi_apm.c |
| **2, the plan as written** | **3.** `zzz` and `ZZZ` refused as root at securelevel 2 with a control; lid, button and real hardware not run | **3.** One small kernel patch (83 lines); worked on its first good build | **3.** Small patch to subr_suspend.c and acpi_apm.c, files that rarely change |

### R9, scope

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, cut** | **3.** By analysis plus one run: the cuts give up nothing the image can run today; the decisive kernel half was not run | **4.** By analysis: two plan files (67 and 151 lines) written in one round; the measurement needed two harness retries | **4.** By analysis: removes two architectures and U's work; each cut is recorded with the test that ends it; one inventory pending |
| 2, keep | **3.** By analysis: nothing given up in the design, nothing gained sooner; relinking stays off as under option 1 | **2.** By analysis: 34 lines of draft, but the plan as written contradicts itself and its gating step has no host | **1.** By analysis: fails fitness for one maintainer: two more architectures, builders and gates at every release |

### R10, no budget

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, interim keys** | **2.** Outside attacks held on the image, but root approved its own request through the unprotected signers file | **2.** Over 1,000 lines in all; one portability fault made every approval fail on the image until fixed | **2.** Own code only, but two kinds of key to guard and an enrolment line per approver |
| 2, wait | **3.** Refusals held in a run with a positive control; staff machines meanwhile keep no invariant | **5.** By analysis: no code; one test-script fault only | **4.** By analysis: nothing to carry now; the open decisions must be revisited, with no date |

### R11, security items

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **privileged groups** | **4.** All 87 groups below 1000 refused at cell entry in a run, with controls; some cases not run | **3.** One small kernel change; worked on the first trial run; one harness fault | **3.** Changes only PukaraBSD's own kernel files inside patch 0101; a test script covers it |
| **verification cache** | **4.** Three attacks that ran on the alpha were refused in a run; NFS, FUSE and the securelevel drop not run | **3.** One small kernel change; one test fix before the run | **3.** Inside PukaraBSD's own kernel file, but depends on vnode and UVM internals |
| **verification lock** | **4.** Verdicts and hashes unchanged in runs on 1 and 2 CPUs; one run each, no real hardware | **4.** About 40 patch lines in one function; worked on the first run | **3.** Inside PukaraBSD's own kernel file, but depends on the kernel lock rules |
| **debugger off** | **4.** Decisive tests passed as root with positive controls; DO-3 not run; reboot after panic not observed | **5.** 9 lines of configuration and 2 gate lines; worked on the first boot | **4.** Own small files only; the check-sysctl gate tests it; no step per release |
| **kernel files immutable** | **4.** Every decisive root attack at securelevel 2 refused against a positive control; BF-8b, BF-9 not run. | **4.** About 120 shipped and build lines; worked on its first boot; faults were the test's. | **2.** Own files, plus one anchored edit of /etc/rc that make-release checks; clashes with real relinking. |
| **fail closed at boot** | **4.** Every decisive failure (FC-1 to FC-7) now stops the boot before any daemon; FC-8 blocked, FC-11 to 13 not run. | **3.** About 270 lines of scripts plus a patched /etc/rc; three rounds (one option fault) before it worked. | **2.** Carries a patch to OpenBSD's /etc/rc, derived at each release, and depends on its step order. |
| **no wxallowed mount** | **3.** No mount is wxallowed and the probe is refused; but root at securelevel 2 can remount wxallowed (WX-3). | **5.** 41 lines of install.site; worked on the first run, no fault. | **3.** Own file only, no patch, no key; but scale 4 needs an automated test and none checks fstab yet. |
| **append-only refusal log** | **2.** Root cannot erase a logged refusal, but editing syslog.conf stops later ones reaching the file | **4.** 24 lines of userland; worked on its first run; rotation left out | **3.** Small own files, but the file grows and needs manual pruning on each machine |
| a key for each purpose and release | **3.** PR-1, PR-2, PR-3 refused with positive controls; boot and installer runs not done; key not immutable | **4.** about 30 lines of scripts, no kernel change, worked on the first run; not rebuilt into an image | **2.** own scripts only, but two new keys per release to make and guard |

### R11, the loader verifies the kernel

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| A, hashes in the loader | **3.** Every tested path refused a changed kernel, but K4d to K4g were blocked | **2.** Loader change, several rounds; the `/bsd.upgrade` handling still fails | **2.** Patch to OpenBSD's loader; rebuild and sign the loader for every kernel |
| B, a signed list of kernels | **4.** Every decisive attack refused in a run, with positive controls; K4f, K4g and K5 not run. | **2.** Large loader patch (2,118 lines, Ed25519 copies included); one build fix, then it worked. | **2.** A loader patch to carry each release, and a new key to guard (the kernel-list key). |

### R12, process

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **model before code (TLA+)** | **4.** By analysis: TLC ran every check; mutations caught; holds for the model, not run on the image | **3.** 435-line model plus 64 and 33 lines; fairness corrected twice; broad run stopped for size | **3.** By analysis: the model must be updated by hand when the cell code changes |

### Desktop (6.3)

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| **1, labwc on Wayland** | **2.** Users kept apart, but a same-user overlay read keys even with the hardened rc.xml | **2.** 2,025 lines of build scripts; several rounds; X4, X5, W8 never ran | **2.** 97 packages and 816 listed entries to refresh at each release; two rc services |
| 2, Xfce on X11 | **1.** Same-user key capture and full screen dumps succeed, by X11's design | **2.** 1,988 lines of scripts, many rounds; Firefox never showed a page | **2.** 179 packages and 1,420 listed files to refresh at each release; root set-ID helpers |
| 3, GNOME or KDE | **1.** In a run, a cell had a root service (accounts-daemon) change a user's entry in `/etc/passwd` (H5), which the desktop's own rules allow; by design it also lists native-code runners and adds 5 to 14 root D-Bus services | **1.** GNOME was installed, listed and flagged on the third run, but its session never started (the run hung and was stopped); Plasma's install stopped with perl out of memory, probably at the shell's data size limit | **1.** 367 to 426 packages to verify, list and flag each release, a disk layout change, and 5 to 14 root services and 36 to 42 polkit actions to review each time |

### Installer (section 7)

| Option | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| 1, a hook in the installer | **4.** A changed set was refused before any disk write (with a control), and the screen stopped a bad install; T9 and H1 were not run | **2.** A large change (about 2,000 lines with tests), including an installer patch; three rounds of fixes before the first install completed; one display fault left | **2.** A 12-hunk patch to `install.sub` and `dot.profile`, plus six whole functions replaced in `pukara.sub`, to fit again at every release |
| 2, the alpha as it is | **2.** A tampered set wrote the disk before refusal; Enter gives an unencrypted disk with `sshd` on; fixes are implementation changes | **5.** Nothing new: the alpha's four lines of `install.sub`; the unattended path worked, the interactive and upgrade paths do not | **2.** A four-line patch to the installer, which changes often; it applies to current OpenBSD today |
| **3, first-boot setup** | **4.** Runs at securelevel 0 and locks after (T6), stops on an unlocked program (T7); T3 and the 600-second gate not run | **3.** 592 lines in the image; two faults found by a dry run and fixed before installs | **2.** Depends on the order of steps in `/etc/rc`, unguarded; plus the alpha's four `install.sub` lines |


## What the new runs showed

Each result below was read in the raw guest output that the option's `results.md` names.

**R11, debugger off.** At securelevel 2 both debugger settings are 0, and root is refused when it tries to raise them. A forced panic prints `syncing disks...` with no debugger prompt; the alpha stops at `ddb{1}>`. Not run: DO-3. One gap: `sysctl.conf` is not on the list, so root can edit it for the next boot.

**R11, kernel files immutable.** On a full image build, root at securelevel 2 cannot change, replace or remove `/bsd`, `/bsd.base`, `/bsd.rd` or `/bsd.booted`; an append to `boot.conf` and a planted `/bsd.upgrade` are refused. The cost (BF-6): writing a new `/bsd` fails too, so kernel relinking would fail at every boot. Decision U has to settle that before this item is adopted.

**R11, fail closed at boot.** The control boots to a login prompt. Seven failures each stop the boot at a single-user prompt on the console, with no login prompt, no daemon and no unlisted program: a bad list signature, a malformed line, a missing control program, a refused batch, a table filled before the list is loaded, a kernel without verification, and mode `off`. On the alpha, six of the seven boot to login and run unlisted code. Blocked: FC-8 (the test tool hung). Not run: FC-11 to FC-13. The cost: the machine stays down until someone repairs it at the console.

**R11, no wxallowed mount.** No file system is mounted `wxallowed`, and the test program that needs it is refused, against a positive control. One test fails (WX-3): root at securelevel 2 can add `wxallowed` again with `mount -u`. The test program was then stopped only by the verification list.

**R11, the append-only refusal log.** With 24 lines of configuration, kernel refusals go to an append-only file. Root at securelevel 2 is refused when it truncates, overwrites, renames or removes the file, or changes its flags. Two limits: of 300 refusals in a burst, 229 were accounted for (30 lines in the file and two "not logged" counts of 199) and 71 appear nowhere (the kernel's rate limit, the same on the alpha); and root can edit `syslog.conf`, after which later refusals do not reach the file. Not run: RL-5.

**R11, a key for each purpose and release.** Run on the build host only, with the verifiers' own commands. With today's single key, the check of the program list accepts the sets' manifest as a list. With a key for each purpose and release, the three swaps are refused and the control is accepted. No image was built or booted with the new keys.

**R11, the loader verifies the kernel, option B.** The loader built after one fix and boots the genuine kernel. It refuses a changed kernel in every case run. It refuses a changed list, a list signed with another key, a list with an old sequence number, a missing list, and a list without its purpose line; in each of those it refuses the genuine `/bsd.base` too. A control with a newer list boots the kernel that list names. Not run: K4f, K4g, K5 (Secure Boot cases) and K7.

**R10 option 1, approvals.** On the image, the approval tests against an outside attacker pass (A1, A2, A3a and A4). An attack by root succeeds: root added its own key to the approvers' file, which is neither immutable nor on the list, and then approved its own request. One fault in the option was fixed on the way (OpenBSD's `od` prints a byte differently from the build host's).

**R7 option 2, packaged agents.** Codex 0.157.0 and Crush 0.96.1 start inside a cell and print their version and help; on the host they are refused, for root too. A real answer from a model is BLOCKED: the guest has no network and no key. Two results about cells: unsigned code runs inside a cell, as rule 15 intends; and a cell can read host files that are readable by everyone, such as the verification list and `/var/log/messages` (G3a, a new failure).

**Desktop option 3, GNOME.** GNOME installed on the image on the third run: 367 packages in 1,230 s, 3,918 files listed and 2,999 flagged. Its session never started: the run hung in test H6 (a Python program run as the desktop user) and was stopped at the 25-minute limit, before the session phase. One attack succeeded before that (H5): from a cell, a D-Bus call had a root service change a user's entry in `/etc/passwd`. Plasma was not tried again.

**Installer option 1, the hook.** The install completed on the fourth round, after three fixes to the option's own code. An unattended install finished, its verification screen passed, and the first boot came up in enforce mode to a login prompt (T1). A set changed after signing was refused before anything was written: the target disk was unchanged, and a control with the good medium installed (T3). The answers reached the installed system, where root logs in with the administration key and in no other way (T4, T5). The first-boot stage ran once at securelevel 0 and its lock held at securelevel 2 (T6); one line it prints at the second boot is wrong. The verification screen stopped a real bad install in round 3 (T7). Not run: the upgrade refusal (T9), the hook failing closed (H1), and the first boot after an interactive install (T2, a test-driver fault). Two of the harness's own verdicts match the wrong text; the raw output shows the passes.

## What changes in the verdicts

The recommendations in `docs/research/option-trials.md` stand, except for these:

| Decision | Before | Now |
|---|---|---|
| R10 no budget | Option 1; its approval tests were blank | Option 1, after one change: make the approvers' file immutable and put it on the list. Until then, root on the machine can approve its own requests |
| R11 debugger off | Adopt, on the baseline's evidence only | **Adopt.** The fix is tested |
| R11 kernel files immutable | Adopt with changes; the fix untested | The fix is tested and holds. Adopt once decision U settles relinking, which the fix would break |
| R11 fail closed at boot | Adopt with changes; the fix untested | **Adopt.** The fix is tested. Decide who repairs a stopped machine at the console |
| R11 no wxallowed mount | Adopt with changes; not run | **Adopt**, and add a kernel rule that refuses `wxallowed` on a remount at securelevel 2 |
| R11 append-only refusal log | Don't adopt yet; no code | Adopt with one change: put `syslog.conf` on the list and make it immutable |
| R11 a key for each purpose and release | Don't adopt yet; no code, no test | Not yet. It works on the build host; run it on an image first. It adds two keys to guard for each release |
| R11 the loader verifies the kernel | Option A; option B had no logs | **Option B is ahead on what ran.** Option A has a fifth of the patch and no extra key; it can be chosen later, after its `/bsd.upgrade` fix, its four blocked cases and a repeatable build. See `docs/research/trials/r11-security/loader-verifies-kernel/comparison.md` |
| R7 agent tooling | Option 2; the agents' output capture was broken | Option 2. The agents start in a cell. Whether they do useful work there still needs a network and a key |
| Desktop option 3 | Ruled out by its package contents; not run | Ruled out by a run as well |
| Installer | Option 3, the only option with passing runs | **Option 3, with option 1's set check added.** Option 1 now runs too, and it alone refuses a changed set before the disk is written; option 3 uses the unchanged installer, which writes the disk first. Each half has run; the combination has not. The alternative is option 1 whole, at the cost of a 12-hunk installer patch and six replaced installer functions |

## New findings that hold whichever options are chosen

These continue the list in `docs/research/option-trials.md`:

13. Root at securelevel 2 can add `wxallowed` to a mounted file system with `mount -u` (R11 no wxallowed mount, WX-3).
14. A cell can read host files that are readable by everyone, such as the verification list and `/var/log/messages` (R7 option 2, G3a).
15. `syslog.conf` and `sysctl.conf` are not on the list and not immutable, so root can change logging and kernel settings for the next boot (R11 refusal log and debugger off).
16. With `/bsd` immutable, kernel relinking fails at every boot (R11 kernel files immutable, BF-6). Decision U has to choose between the two.
17. A file that names who may approve must itself be immutable and on the list. Root used an unprotected one to approve its own request (R10 option 1); the same attack worked against R5 option 2.
18. From a cell, a call on the system D-Bus reached a root service that changed `/etc/passwd` (desktop option 3, H5). Any desktop that brings root D-Bus services has this path.

Points found in OpenBSD itself are kept in the private upstream note.

## What could not be run

- **R7 option 1, the Linux guest:** BLOCKED. vmm does not attach under QEMU's software emulation, so its implementation rating is 1.
- **Desktop option 3:** the GNOME session never started, and Plasma's install stopped with perl out of memory in the first trials, probably at the shell's data size limit (not retried).
- **Hardware:** real graphics, suspend and resume on a laptop, FIDO2 tokens and Secure Boot on a real machine.
- **Models for the agents:** the guests have no network and no key.
- **The other tests marked NOT RUN or BLOCKED** in each option's `results.md`. Each assessment names the ones that matter for its security rating.

From about 20:20 UTC on 6 December the runs were held to half of the build host's processors and memory, with at most three guests at a time, at the maintainer's request. That slowed the last runs but stopped none of them.

## What is still open

This adds to the open list in `docs/research/option-trials.md`:
- **R10 option 1:** protect the approvers' file, then run the root attack again.
- **R11 kernel files immutable:** decision U on relinking.
- **R11 fail closed:** FC-8 with a fixed test tool; FC-11 to FC-13.
- **R11 no wxallowed mount:** the kernel rule against the remount, and a test of `fstab` in the gate.
- **R11 refusal log:** protect `syslog.conf`; rotation; RL-5.
- **R11 a key for each purpose and release:** an image build and a boot with the new keys.
- **R11 loader, option B:** K4f, K4g, K5 and K7. Option A: the items in its comparison.
- **Cells:** decide what a cell may read of the host (finding 14).
- **Desktop option 1:** still the only candidate; its confined-client setup is not built.
- **Installer:** option 3 with option 1's set check, as a combination. For option 1: the first boot after an interactive install (T2), the upgrade refusal (T9), H1 and H3, and the wrong line at the second boot.
