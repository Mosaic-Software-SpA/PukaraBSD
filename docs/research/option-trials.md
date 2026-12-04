# Option trials: results and verdicts

These are the trials of the options in the third audit (`docs/plans/third-audit.md`):
- R1 to R12 (section 5);
- the desktop options (6.3);
- the agent tooling (6.4);
- the installer (section 7).

They ran from 2 to 4 December 2026.

**How the options were kept apart ("rolled back").** Each option was built on its own branch, `trial/<name>`, from the same commit, d48e75f. Each had its own build directory, with copy-on-write disk images over the alpha's, so no option saw another's changes.

**What each option has.** Every option has a test plan, written and committed before any code, and a results file. Both are under `docs/research/trials/<decision>/<option>/`. A decision with two options also has a `comparison.md`. This page collects the verdicts. The evidence, with paths to logs and screenshots, is in those files and on the trial branches. Nothing has been merged into the build: the decisions stay with the maintainer, and `docs/plans` is unchanged.

**The rubric.** Every option is judged on three things:
- **Security:** does it keep the four invariants?
- **Soundness:** does it work as described, shown by a test with a positive control?
- **Fitness:** can staff and one maintainer live with it?

The verdicts are graded by how much evidence stands behind them:

| Grade | Meaning |
|---|---|
| **Tested** | Settled by runs in a guest. |
| **Provisional** | Rests on partial runs, or on analysis of the design or source. |
| **Undecided** | The trials did not produce enough evidence to choose. |

## Limits that apply throughout

- **No KVM on the build host.** Every guest ran under QEMU's software emulation (TCG). A boot, a script and a power-off take about 50 s, and an image build about 6.5 min.
- **No vmm.** vmm does not attach under TCG, so the Linux guest (R7 option 1) could not be tried.
- **No real hardware.** No graphics hardware, no suspend and resume, no Wi-Fi. These tests are **BLOCKED** and say which hardware they need.
- **Usage limits, and two restarts.** The work was stopped twice by usage limits and twice by session restarts (3 and 4 December). Runs that were in flight at a restart left empty or truncated logs, and are recorded as **NOT RUN**. To keep usage down, the last pass wrote up existing evidence instead of starting new runs. Every result marked "NOT RUN (budget)" is a test that can still be run; none of them was found to fail.
- **Validation.** I checked key claims against the raw logs and screenshots myself:
  - the R1 mutation table;
  - the R11 baseline log (BF-4, BF-5 and ddb);
  - VL-3's timings in the vexec-lock runs;
  - the Xfce and labwc screenshots.

  The other figures are the trial agents' readings of their logs. Each one names its log.

## Verdicts

| Decision | Recommended | Grade | Main reason |
|---|---|---|---|
| R1 boot-test gate | **Repair it** (opt. 1) | Tested | Of 9 injected regressions, the repaired gate failed all 8 that ran; the unchanged gate passed 7 of 9 with exit 0, and one (M7) left no trace at all |
| R2 fitness test | **Opt. 1, in the trial's tight wording B** | Provisional (analysis) | Wording B keeps the four invariants and resists every gaming test; option 2 and the audit's wording A do not |
| R3 machine roles | **Opt. 1** | Provisional (analysis) | Keeps tier 1 with no new departure; option 2 rests on two untested mechanisms |
| R4 update path | **Undecided**; opt. 3 ruled out | Partly tested | Opt. 3 (subset flags) fails its own baseline at securelevel 2. Opt. 2 (A/B) passes its baseline, but its attack tests were cut off. Opt. 1 (staged) never ran on a fixed image |
| R5 person's own code | **Undecided**; leans opt. 1 by design | No runtime results | Opt. 1's setup found a real defect (`/workspace` unreachable from a cell); opt. 2's image build stalled at the installer |
| R6 packages in a cell | **Undecided**; leans opt. 2 by design | No guest results | Opt. 1 lets root run 508 listed files, interpreters among them, with no reboot; the 36 packages' hashes do match (K9a) |
| R7 / 6.4 agent tooling | **Packaged agents only, for now** (opt. 2) | Partly tested | The Linux guest is BLOCKED (no vmm under TCG); the package route installs and verifies, but the agents' output capture was broken |
| R8 laptops | **Undecided** | Not tested | Neither kernel was built. Finding: the alpha image does **not** enforce AF (`ZZZ` at securelevel 2 starts hibernation) |
| R9 scope | **Opt. 1 (cut), in the draft's wording** | Provisional (analysis plus runs) | Option 2 cannot be carried out as written. M2 shows that relinking at boot plus enforce gives no login prompt |
| R10 no budget | **Opt. 1, interim keys** | Provisional | Its release half passed every test; "wait" is not fit for daily work and has no end date. Its approval tests (A1–A4) are blank, and FIDO2 used a software stand-in |
| R11 security items | per item, below | mixed | |
| R12 process | **Adopt: model before code** | Tested (TLC) | The TLA+ model of cells found real counterexamples in the kernel patch (below) |
| 6.3 desktop | **labwc, with a confined client model**; neither light desktop is fit as configured; GNOME and KDE ruled out | Partly tested | See below |
| 7 installer | **Opt. 3, first-boot setup** | Tested (most points) | Five tests pass, two partly; opt. 1's chain was cut off; opt. 2, the baseline, fails 5 of the 7 points |

### R11, item by item

| Item | Recommendation | Evidence |
|---|---|---|
| privileged-groups | **Adopt** | Tested: 15 PASS, 2 FAIL. On the alpha, a process entered a cell with any of the 87 privileged groups; the trial kernel refuses every group ID below 1000 at entry |
| vexec-cache | **Adopt** | Tested: on the alpha, three writers made the cache pass a changed program (`PWNED` ran); the trial kernel refuses all three |
| vexec-lock | **Adopt** | Tested, and checked in the raw run: while 512 MiB is hashed, the worst wait for other processes falls from 17.1 s to 25.4 ms with 2 CPUs, and from 9.6 s to 200 ms with 1 (limits 100 and 500 ms). The hash is slightly slower per attempt with 2 CPUs |
| ddb-off | **Adopt** | Baseline only: `ddb.panic=1` at securelevel 2, so a panic stops in the debugger, which can read the disk key |
| fail-closed | Adopt with changes | Baseline only: a bad signature, a missing kctl, or mode `off` still boots and runs unlisted code. The fix is untested |
| bsd-flags | Adopt with changes | Baseline only, checked in the log: a planted `/bsd`, or a `/bsd.upgrade`, boots to login at securelevel 2 without verification. Still to settle: the fix's effect on kernel relinking |
| no-wxallowed | Adopt with changes | Static; WX-0..4 are to be run on a built image |
| refusal-log | Don't adopt yet | No code; on the baseline, root can erase the refusal log |
| purpose-release | Don't adopt yet | No code, no test |
| loader verifies kernel | **Opt. A, hashes in the loader** | Runtime evidence only for A. First fix its `/bsd.upgrade` handling (a `/bsd.upgrade` would start again on every boot) and the non-repeatable loader build (K7), then re-run K4d–K4g. Opt. B has no logs |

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
| Runs under enforce at securelevel 2 | Yes: labwc, foot and Firefox ESR, zero refusals | Yes: Xfce and its terminal (screenshot `w5a-terminal.png`) | Not run: `pkg_add` ran out of memory |
| Browser | Firefox ESR ran | **FAIL**: Firefox never showed a page in 3,600 s | Not run |
| Two users kept apart | Yes: refused at the socket, at ktrace and at kill | Yes, by the X cookie (mode 0600): another user without it is refused | n/a |
| One user's programs kept apart | **No**: overlay keylogging even with the hardened `rc.xml`, virtual-keyboard injection, window listing | **No**: key capture and full screen dumps by design | n/a |
| Untrusted clients can be confined | Yes: the security-context socket withholds those protocols | No equivalent in X11 | n/a |
| Fits the list's rules | Yes: 1,735 files, immutable | Yes | **No**: Python, LLVM and gjs on the host; WXNEEDED shells; 5–14 root D-Bus services; `/usr/local` too small |

**Recommendation: labwc.** Run the person's own programs normally, and anything less trusted, such as agents and downloaded tools, through the security-context socket. labwc is the only option where same-user isolation can be had at all, and the only one where the browser worked. It is **not fit as configured**: the confined-client setup still has to be built and tested.

**A working desktop.** Both light desktops come up on the PukaraBSD image under enforce, with a terminal; labwc also ran the browser. Real graphics, giving the screen back after a console switch, and suspend need Intel or AMD hardware: QEMU has no DRM device.

### Installer (section 7), the three options compared

| | Opt. 1: `pukara.sub` hook | Opt. 2: alpha as is | Opt. 3: first-boot setup |
|---|---|---|---|
| Changes to OpenBSD's files | 2 hook lines plus the section 7.4 fixes: 12 hunks, about 15 lines, fuzz 0 | none | none to the installer |
| Unattended install | NOT RUN (chain cut off) | baseline | **PASS** (T1) |
| Setup screens | Not captured | n/a | **PASS** (T2): the text is in its results; pressing Enter on an unencrypted disk halts, the safe default |
| Runs before the lock, then locked | by design | n/a | **PASS** (T6): runs at securelevel 0, files `schg`, level 2 afterwards |
| Stops on a failed check | by design | n/a | **PASS** (T7): one unlocked program stops the boot |
| Tampered set refused | NOT RUN | **fails** | No result: logs end before any refusal (shares the installer with opt. 2) |
| Upgrade | NOT RUN | n/a | BLOCKED: the release disk was not found |
| The yardstick's 7 points | provisional | **fails 1, 3, 5, 6, 7** | meets them, except T3 |

**Recommendation: option 3**, which leaves OpenBSD's installer as it is and runs PukaraBSD's questions in a first-boot program before the securelevel rises. It is the only option with passing runs. It also adds the least to OpenBSD's own files. Its gaps:
- T3 needs a rerun;
- the 600-second unattended timeout is untested;
- it depends on the order of steps in `/etc/rc`;
- an install made without encryption can be fixed only by reinstalling.

Option 1 can still be compared on T1–T7 later, at the cost of a patch to OpenBSD's installer that must be carried forward. Whichever option is chosen, option 2's failures need fixing, and above all a tampered set must be refused.

## Findings that hold whichever options are chosen

These are gaps in the current alpha image, found by the trials' baseline runs:
1. A planted `/bsd`, or a `/bsd.upgrade`, boots at securelevel 2 without verification (R11 bsd-flags).
2. A bad list signature, a missing kctl, or mode `off` still boots and runs unlisted code (R11 fail-closed).
3. The panic debugger is reachable (`ddb.panic=1`) (R11 ddb-off).
4. Hibernation is not refused (AF) (R8).
5. The unchanged boot gate passes 7 of 9 injected regressions (R1).
6. A process can enter a cell with privileged groups, and the vexec cache can be fooled by a writer (R11 kernel items). Both are fixed on their trial branches.
7. The cell patch's counterexamples from the model (R12).
8. `/workspace` cannot be entered from a cell (R5 option 1 setup).

Points the trials found in OpenBSD itself are kept in a private note, as the upstream procedure requires.

## What would settle the undecided ones

Each of these is a single run, or a short chain of runs, on the trial branches as they stand:
- **R4:**
  - option 1: rebuild, then `seq.py` and `u4.py`;
  - option 2: U3a and the other U tests.
- **R5:** fix `/workspace` in `install.site`, then C1–C3; find out why option 2's image build stalls.
- **R6:** option 1's rebuild was started; then the guest K tests. Option 2's image is still to build.
- **R8:** rebuild the hibernate-disk kernel after its source-check fix, then try a resume; real S3/S4 needs a laptop.
- **R7:** fix the output capture (OpenBSD's `head` lacks the option used) to see whether the agents do useful work in a cell.
- **Desktop:** build and test labwc's confined-client setup; try Xfce's Firefox once more; test real graphics on hardware.
- **Installer:** option 3's T3, and the timeout.
