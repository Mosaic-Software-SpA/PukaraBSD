# Option trials: results and verdicts

These are the trials of the options in the third audit (`docs/plans/third-audit.md`):
- R1 to R12 (section 5);
- the desktop options (6.3);
- the agent tooling (6.4);
- the installer (section 7).

They ran from 2 to 6 December 2026. The runs that settled R4, R5, R6 and R8 were made on 6 December. A last pass on the same day ran the options that still had little or no run behind them, and rated every option for security, ease of implementation and ease of maintenance: see `docs/research/option-ratings.md`. Where that pass changed a verdict, this page has been updated.

**How the options were kept apart ("rolled back").** Each option was built on its own branch, `trial/<name>`, from the same commit, d48e75f. Each had its own build directory, with copy-on-write disk images over the alpha's, so no option saw another's changes.

**What each option has.** Every option has a test plan, written and committed before any code, and a results file. Both are under `docs/research/trials/<decision>/<option>/`. A decision with two options also has a `comparison.md`. This page collects the verdicts. The evidence, with paths to logs and screenshots, is in those files and on the trial branches. Nothing has been merged into the build. The decisions stayed with the maintainer, who on 8 December 2026 decided twenty-one of the options: they are decisions BY to CS in `docs/plans/README.md`, which also lists what was left open.

**The rubric.** Every option is judged on three things:
- **Security:** does it keep the four invariants?
- **Soundness:** does it work as described, shown by a test with a positive control?
- **Fitness:** can staff and one maintainer live with it?

The verdicts are graded by how much evidence stands behind them:

| Grade | Meaning |
|---|---|
| **Tested** | Settled by runs in a guest. |
| **Provisional** | Rests on partial runs, or on analysis of the design or source. |

## Limits that apply throughout

- **No KVM on the build host.** Every guest ran under QEMU's software emulation (TCG). A boot, a script and a power-off take about 50 s, and an image build about 6.5 min.
- **No vmm.** vmm does not attach under TCG, so the Linux guest (R7 option 1) could not be tried.
- **No real hardware.** No graphics hardware, no suspend and resume, no Wi-Fi. These tests are **BLOCKED** and say which hardware they need.
- **Usage limits and restarts.** The work was stopped twice by usage limits and three times by session restarts (3 and 4 December). Runs that were in flight at a restart left empty or truncated logs. For R4, R5, R6 and R8 those runs were made again on 6 December, this time detached from the session so that a restart could not stop them. For the other decisions, the last pass wrote up the evidence that existed instead of starting new runs: every result marked "NOT RUN (budget)" is a test that can still be run, and none of them was found to fail. The rating pass of 6 December then ran the options with the least evidence; their tests that are still not run are named in their results.
- **Validation.** I checked key claims against the raw logs and screenshots myself:
  - the R1 mutation table;
  - the R11 baseline log (BF-4, BF-5 and ddb);
  - VL-3's timings in the vexec-lock runs;
  - the Xfce and labwc screenshots.

  - every result of the 6 December settling runs (R4, R5, R6 and R8): each pass or fail was read in the raw guest output that the results file names.
  - every result of the 6 December rating runs (six R11 items, loader option B, R10's approvals, R7 option 2, GNOME and installer option 1), in the same way.

  The other figures are the trial agents' readings of their logs. Each one names its log.

## Verdicts

| Decision | Recommended | Grade | Main reason |
|---|---|---|---|
| R1 boot-test gate | **Repair it** (opt. 1) | Tested | Of 9 injected regressions, the repaired gate failed all 8 that ran; the unchanged gate passed 7 of 9 with exit 0, and one (M7) left no trace at all |
| R2 fitness test | **Opt. 1, in the trial's tight wording B** | Provisional (analysis) | Wording B keeps the four invariants and resists every gaming test; option 2 and the audit's wording A do not |
| R3 machine roles | **Opt. 1** | Provisional (analysis) | Keeps tier 1 with no new departure; option 2 rests on two untested mechanisms |
| R4 update path | **Opt. 1, staged updates** | Tested | Options 1 and 2 both stop a root attacker's planted or altered update; option 1 also passes the power-cut series, which option 2 fails; option 3 lets root replace and roll back its unflagged files |
| R5 person's own code | **Opt. 1, a development cell** | Tested | Every boundary test that ran held. Option 2's approval admits more than the approved code (H4), and root can take the approval over (H5) |
| R6 packages in a cell | **Opt. 2, by approval from the next boot** | Tested (decisive tests) | Before the reboot the package is refused, for root too; bad requests are refused at boot. With option 1, root at securelevel 2 installed and ran python and node with no approval and no reboot |
| R7 / 6.4 agent tooling | **Packaged agents only, for now** (opt. 2) | Partly tested | The Linux guest is BLOCKED (no vmm under TCG); the packaged agents install, verify and start inside a cell, and the host refuses them. A real answer from a model needs a network and a key |
| R8 laptops | **Opt. 2, the plan as written, for now** | Tested in QEMU | Its kernel refuses suspend and hibernation. Option 1's hibernation works and writes only ciphertext, but fails one confidentiality test after resume (private note). Neither has run on a real laptop |
| R9 scope | **Opt. 1 (cut), in the draft's wording** | Provisional (analysis plus runs) | Option 2 cannot be carried out as written. M2 shows that relinking at boot plus enforce gives no login prompt |
| R10 no budget | **Opt. 1, interim keys, after one change** | Tested (software stand-in for FIDO2) | Its release half passed every test, and its approval tests pass against an outside attacker. But root added its own key to the approvers' file and approved its own request: that file must be immutable and on the list. "Wait" is not fit for daily work and has no end date |
| R11 security items | per item, below | mixed | |
| R12 process | **Adopt: model before code** | Tested (TLC) | The TLA+ model of cells found real counterexamples in the kernel patch (below) |
| 6.3 desktop | **labwc, with a confined client model**; neither light desktop is fit as configured; GNOME and KDE ruled out, now by a run as well | Partly tested | See below |
| 7 installer | **Opt. 3, first-boot setup, with opt. 1's set check added** | Tested (each half, not the combination) | Opt. 3: five tests pass, two partly. Opt. 1 now installs too, and it alone refuses a changed set before the disk is written (T3). Opt. 2, the baseline, fails 5 of the 7 points |

### R11, item by item

| Item | Recommendation | Evidence |
|---|---|---|
| privileged-groups | **Adopt** | Tested: 15 PASS, 0 FAIL (the baseline failed 15). On the alpha, a process entered a cell with any of the 87 privileged groups; the trial kernel refuses every group ID below 1000 at entry |
| vexec-cache | **Adopt** | Tested: on the alpha, three writers made the cache pass a changed program (`PWNED` ran); the trial kernel refuses all three |
| vexec-lock | **Adopt** | Tested, and checked in the raw run: while 512 MiB is hashed, the worst wait for other processes falls from 17.1 s to 25.4 ms with 2 CPUs, and from 9.6 s to 200 ms with 1 (limits 100 and 500 ms). The hash is faster per attempt with 2 CPUs (about 12 s against 14 to 17 s) and slightly slower with 1 (about 10 s against 9.3 s) |
| ddb-off | **Adopt** | Tested: at securelevel 2 both settings are 0 and root cannot raise them; a forced panic shows no debugger prompt, where the alpha stops in the debugger, which can read the disk key. `sysctl.conf` should go on the list |
| fail-closed | **Adopt** | Tested: a bad signature, a malformed line, a missing kctl, mode `off` and three more failures each stop the boot at a single-user console prompt, before any daemon or login. On the alpha six of the seven boot and run unlisted code. FC-8 is blocked. The cost: a stopped machine waits for a repair at the console |
| bsd-flags | Adopt once decision U settles relinking | Tested: root at securelevel 2 cannot change, replace or remove the kernel files, append to `boot.conf` or plant a `/bsd.upgrade`. But a new `/bsd` cannot be written either, so kernel relinking would fail at every boot (BF-6) |
| no-wxallowed | **Adopt**, with a kernel rule against the remount | Tested: no mount is `wxallowed` and the test program is refused. WX-3 fails: root at securelevel 2 can add `wxallowed` again with `mount -u` |
| refusal-log | Adopt with one change | Tested: root cannot erase or replace the append-only log. Root can still edit `syslog.conf`, which stops later lines: put it on the list. Of a burst of 300 refusals, the file holds 30 lines and two "not logged" counts totalling 199, so 229 are accounted for and 71 appear nowhere (the kernel's rate limit) |
| purpose-release | Not yet | Tested on the build host only: today's one key accepts the sets' manifest as a program list; a key for each purpose and release refuses the three swaps. No image was built with the new keys, and it adds two keys to guard for each release |
| loader verifies kernel | **Opt. B, a signed list of kernels, is ahead on what ran** | Tested: B refuses a changed kernel and a changed, re-signed, old or missing list in every case run, with controls; K4f, K4g, K5 and K7 are not run. Opt. A has a fifth of the patch and no extra key, but its `/bsd.upgrade` handling fails, four cases are blocked and its build is not repeatable. See the comparison in `docs/research/trials/r11-security/loader-verifies-kernel/` |

### R12: what the model found

TLC 1.8.0 checked properties P1–P4, P6 and P7L, and P5 on most paths: all hold. The counterexamples, each mapped to the kernel code:
- A tracer attached before entry keeps its ptrace powers into the cell.
- When the dying-cell table is full, a cell can never be killed (ENOSPC).
- The process cap is passed by concurrent forks, by an exec into a full cell, and by lowering the cap.
- kmem can be carried into a cell.
- Threads are not counted.
- `getppid` shows the host parent.

The full run stopped at depth 9 of 12. These are kernel follow-ups for the cell patch, whichever options are chosen.

### Desktop (6.3), the three options compared

| | Opt. 1: labwc on Wayland | Opt. 2: Xfce on X11 | Opt. 3: GNOME or KDE |
|---|---|---|---|
| Runs under enforce at securelevel 2 | Yes: labwc, foot and Firefox ESR, zero refusals | Yes: Xfce and its terminal (screenshot `w5a-terminal.png`) | No: GNOME installed (367 packages, 3,918 files listed), but its session never started; Plasma's `pkg_add` stopped with perl out of memory, probably at the shell's data size limit (not checked, not retried) |
| Browser | Firefox ESR ran | **FAIL**: Firefox never showed a page in 3,600 s | Not run |
| Two users kept apart | Yes: refused at the socket, at ktrace and at kill | Yes, by the X cookie (mode 0600): another user without it is refused | n/a |
| One user's programs kept apart | **No**: overlay keylogging even with the hardened `rc.xml`, virtual-keyboard injection, window listing | **No**: key capture and full screen dumps by design | n/a |
| Untrusted clients can be confined | Yes: the security-context socket withholds those protocols | No equivalent in X11 | n/a |
| Fits the list's rules | Yes: 1,735 files, immutable | Yes | **No**: Python, LLVM and gjs on the host; WXNEEDED shells; 5–14 root D-Bus services, one of which changed `/etc/passwd` for a caller in a cell (H5); `/usr/local` too small |

**Recommendation: labwc.** Run the person's own programs normally, and anything less trusted, such as agents and downloaded tools, through the security-context socket. labwc is the only option where same-user isolation can be had at all, and the only one where the browser worked. It is **not fit as configured**: the confined-client setup still has to be built and tested.

**A working desktop.** Both light desktops come up on the PukaraBSD image under enforce, with a terminal; labwc also ran the browser. Real graphics, giving the screen back after a console switch, and suspend need Intel or AMD hardware: QEMU has no DRM device.

### Installer (section 7), the three options compared

| | Opt. 1: `pukara.sub` hook | Opt. 2: alpha as is | Opt. 3: first-boot setup |
|---|---|---|---|
| Changes to OpenBSD's files | 2 hook lines plus the section 7.4 fixes: 12 hunks, about 15 lines, fuzz 0 | none | none to the installer |
| Unattended install | **PASS** (T1), on the fourth round, after three fixes | baseline | **PASS** (T1) |
| Setup screens | Shown in the interactive transcript, with safe defaults on Enter; the first boot after it was not reached (T2, a test-driver fault) | **FAIL** (T2): Enter gives no site set, no encryption and `sshd` on | **PASS** (T2): the text is in its results; pressing Enter on an unencrypted disk halts, the safe default |
| Runs before the lock, then locked | **PASS** (T6): runs once at securelevel 0, and the lock holds at level 2; one line it prints at the second boot is wrong | **FAIL** (T6): there is no such stage | **PASS** (T6): runs at securelevel 0, files `schg`, level 2 afterwards |
| Stops on a failed check | **PASS** (T7): the verification screen stopped a real bad install | **FAIL** (T7): a listed file without its flag boots to `login:` without a word | **PASS** (T7): one unlocked program stops the boot |
| Tampered set refused | **PASS** (T3): refused before anything is written; the target disk is unchanged, and a control installs | **fails**: refused, but only after the disk is written | No result: logs end before any refusal (shares the installer with opt. 2) |
| Upgrade | NOT RUN | **FAIL** (T9): not refused; leaves a half-upgraded disk | BLOCKED: the release disk was not found |
| The yardstick's 7 points | meets those its tests reached; the upgrade (T9) is not run | **fails 1, 3, 5, 6, 7** | meets them, except T3 |

**Recommendation: option 3, with option 1's set check added.** Option 3 leaves OpenBSD's installer as it is and runs PukaraBSD's questions in a first-boot program before the securelevel rises. It was the easier of the two to build, and it carries no replaced installer functions. Its gaps:
- it uses the unchanged installer, which writes the target disk before it refuses a changed set (option 2's T3 failure);
- the 600-second unattended timeout is untested;
- it depends on the order of steps in `/etc/rc`;
- an install made without encryption can be fixed only by reinstalling.

Option 1 closes the first gap: its hook verifies every set before anything is written, and that ran (T3). The hook itself is two lines of `install.sub` plus the check. Adding that part to option 3 has not been tried as a combination; each half has run.

**The alternative is option 1 whole.** It now installs, boots in enforce mode and passes T1 and T3 to T7. It asks its questions in the installer, so nothing waits for the first boot. Its cost is a 12-hunk patch to OpenBSD's installer and six replaced installer functions, to be fitted again at each release; one of those functions has already changed in OpenBSD's current sources without any error showing. The ratings are 4, 2, 2 for option 1 and 4, 3, 2 for option 3.

Whichever is chosen, option 2's other failures need fixing.

## Findings that hold whichever options are chosen

These are gaps in the current alpha image, found by the trials' baseline runs:
1. A planted `/bsd`, or a `/bsd.upgrade`, boots at securelevel 2 without verification (R11 bsd-flags). A tested fix is on its trial branch; it conflicts with relinking (item 16).
2. A bad list signature, a missing kctl, or mode `off` still boots and runs unlisted code (R11 fail-closed). A tested fix is on its trial branch.
3. The panic debugger is reachable (`ddb.panic=1`) (R11 ddb-off). A tested fix is on its trial branch.
4. Hibernation is not refused (AF) (R8).
5. The unchanged boot gate passes 7 of 9 injected regressions (R1).
6. A process can enter a cell with privileged groups, and the vexec cache can be fooled by a writer (R11 kernel items). Both are fixed on their trial branches.
7. The cell patch's counterexamples from the model (R12).
8. `/workspace` cannot be entered from a cell (R5 option 1 setup). Fixed on its trial branch.
9. A FAT disk that is not the EFI partition mounts read-write at securelevel 2, against rule H (R8, L4b).
10. `rc.securelevel` and `/` are not flagged, so root can edit the boot script and run unlisted code after a reboot (R4 option 1, L1 to L3). This is the same gap as items 1 and 2, seen again.
11. In a cell, a disk quota was not enforced and a long-running service died (R5 option 1, C5.7 and C5.4).
12. python's `ctypes` does not work on the host under vexec, and `pkg_delete` leaves flagged files on disk (R6 option 1).
13. Root at securelevel 2 can add `wxallowed` to a mounted file system with `mount -u` (R11 no-wxallowed, WX-3).
14. A cell can read host files that are readable by everyone, such as the verification list and `/var/log/messages` (R7 option 2, G3a).
15. `syslog.conf` and `sysctl.conf` are not on the list and not immutable, so root can change logging and kernel settings for the next boot (R11 refusal-log and ddb-off).
16. With `/bsd` immutable, kernel relinking fails at every boot (R11 bsd-flags, BF-6). Decision U has to choose between the two.
17. A file that names who may approve must itself be immutable and on the list. Root used an unprotected one to approve its own request (R10 option 1); the same attack worked against R5 option 2.
18. From a cell, a call on the system D-Bus reached a root service that changed `/etc/passwd` (desktop option 3, H5). Any desktop that brings root D-Bus services has this path.

Points the trials found in OpenBSD itself are kept in a private note, as the upstream procedure requires.

## R4, R5, R6 and R8: the settling runs

The four comparisons are in `docs/research/trials/<decision>/comparison.md`. In short:

- **R4, update path: option 1 (staged).** Refused at boot: a wrong-key bundle copied straight into the staging directory, a bundle altered after staging, link redirects and a replay. Seven power cuts each ended at one whole release. Option 2 (two system partitions) also stopped the attack that was run, and it alone switches back by itself when a new release fails its first boot; but a power cut during staging left it needing a manual `fsck`, and it costs two reboots, a checking boot of about 145 s and a second system of 10.2 GB. Option 3 (flags on a subset) fails: root replaced a site script that then ran through the shell, and rolled the site back to an older release.
- **R5, a person's own code: option 1 (a development cell).** The person's program runs in the cell and is refused on the host; from the cell, the host's processes, files and other cells were out of reach; nothing written from the cell survived to run after a reboot. Entering takes 0.13 s. With option 2 the approved code reaches the person's key and files on the host, an approved runner ran an unapproved payload, and root swapped the approval key and approved its own program.
- **R6, packages for cells: option 2 (by approval, from the next boot).** Before the reboot the approved package is refused, for root too; after it, it runs; a request signed with the wrong key and one changed after signing are refused at boot. Option 1 works as designed, which means that root at securelevel 2 installed and ran python and node at once. Before adopting option 2, try the R5 key-swap attack against its package key.
- **R8, laptops: option 2 (as written), for now.** Its kernel refuses `ZZZ` and `zzz` at securelevel 2 and keeps running. Option 1's hibernation works, resumes the same session and writes only ciphertext, but it fails one confidentiality test after resume, recorded in the private note. Option 1 would suit laptops better, so it is worth coming back to once that is resolved. Neither has run on a real laptop.

## What is still open

- **R4:** option 1's d10 and K8 (driver faults), the write-cache case, and what happens when an applied release does not boot; option 2's remaining attack variants.
- **R5:** option 1's quota and long-running service, and four blocked checks.
- **R6:** whether a package works inside a cell, for both options; the key-swap attack on option 2; option 2's K4–K8.
- **R8:** option 1's failed test and its disk checks; option 2's remaining disk checks; a real laptop for both.
- **R7:** give the agents a network and a key in a cell, to see whether they do useful work there; decide what a cell may read of the host (finding 14).
- **Desktop:** build and test labwc's confined-client setup; try Xfce's Firefox once more; test real graphics on hardware.
- **Installer:** option 3 with option 1's set check, as a combination; option 3's timeout; option 1's T2 first boot, T9, H1 and H3, and the wrong line at its second boot.
- **R10 and R11:** the items listed under "What is still open" in `docs/research/option-ratings.md`.
