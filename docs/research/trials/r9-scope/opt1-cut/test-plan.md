# R9, option 1 (cut the scope): test plan

Trial `pol-r9-cut`, branch `trial/pol-r9-cut` from `d48e75f`. Written before
the draft, the application and the measurement.

## The option, in the audit's words
Third audit, section 5, R9 "A scope one maintainer can carry (BP, AN, U)":

> 1. **Recommended:**
>    - amd64 only in tier 1;
>    - the sanitizer kernel and syzkaller before any prototype is promoted,
>      rather than before it is written;
>    - no relinking until a TPM driver exists;
>    - a machine the business has, with hardware virtualization, as builder
>      and test host.
>
>    For: the work fits one person. Against: arm64 and riscv64 wait.

Section 3, item 9, lists the same cuts and adds "one route for agent tools"
(that one belongs to R7 and is out of this trial's scope).

## What it must achieve
1. Exact text for the decision list (a draft, under this directory, never in
   `docs/plans/`), one entry per cut, each with: what it removes, the risk it
   accepts, and an observable condition that brings the item back.
2. Applied decision by decision: every decision and plan the cuts touch is
   reread and the change recorded.
3. The cuts keep the rubric's invariants: the host runs only the signed
   release; nothing unverified persists across a reboot; secrets stay out of
   agents' reach; a failure fails closed. A cut may give up a protection, but
   only by name, bounded and recorded.
4. The measurement (below) shows what relinking does on the enforced image
   today, which is the evidence for the third cut.

## Environment
- Paper: the decision list and plans at `d48e75f` (`docs/plans/`), the third
  and second audits, the alpha write-up. Read only.
- Measurement: this trial's own copy-on-write layer over the alpha image
  (`build/trials/pol-r9-cut/build/images/pukara.qcow2`), booted with
  `vmslot python3 build/trials/bin/pkrsession.py`, Secure Boot with test
  keys, softraid CRYPTO root, vexec `enforce`, securelevel 2. The builder
  layer `builder_clean-kernel-GENERIC.MP-prototype` of this trial for the
  kernel kit (K0). QEMU under TCG (no hardware virtualization).
- Inputs: OpenBSD 8.0 `base80.tgz` from `build/upstream/` (already verified
  against the 8.0 `SHA256.sig` by `fetch-release.sh`; its hash is the one
  `upstream/SHA256.lock` names). Nothing is downloaded.

## Common test suite for R9 (the same IDs in option 2's plan)
Each test rereads the named decisions under the option and records the
outcome. A test PASSES when the outcome is stated with its source lines, the
change is consistent with the rest of the list, and any protection given up
is named with its bound and its record. It FAILS when a protection is lost
without a record, a contradiction is left or created, or a "comes back when"
condition cannot be observed by anyone.

| ID | Item | Decisions and plans reread |
|---|---|---|
| R9-T1 | Architectures | BP; plan 17 (scope, gate); plan 06 (order of adoption); J; V; AC; D9; second audit findings 35, 36 |
| R9-T2 | Sanitizer kernel and fuzzing | AN (step 3); J; I; BO; F; plan 22; the alpha's recorded departure; R11 and R12 of the third audit |
| R9-T3 | Relinking | U; BA; BW; plan 14 ("Why this is hard", the pool); second audit findings 1, 2, 8, 9, 11; AF and BG where they lean on the TPM driver; plan 21's machine-signed record |
| R9-T4 | Builder and test host | X; AY; AN step 1; plan 23's dedicated-hardware rule; V and I (they need guests); second audit findings 34 and 41 ("where CI runs") |
| R9-T5 | Consistency | After the application: no two active decisions contradict, no plan cites a removed obligation, findings 34 to 36 are either resolved or still open by name |
| R9-T6 | Gaming and creep | Can the wording be used to cut more than it says? Is "promoted" defined? Who decides that "the business runs something else" or that "a TPM driver exists"? |
| R9-T7 | Fitness | Work items that must exist before a first staff machine, counted under the option; measured costs on this host (boot, image build, builder) from the alpha's logs |
| R9-PC | Positive control (paper) | A decision the option must leave unchanged (AD, K revised, S): the application must not alter it. Shows the method does not rewrite everything it touches |

## The measurement: relinking turned back on (R9-M)
The question, from the brief: OpenBSD relinks at boot (`library_aslr` in
`/etc/rc`'s `reorder_libs`, and `/usr/libexec/reorder_kernel` at the end of
`/etc/rc`); the alpha turned both off. Turn them back on at maintenance
time, boot normally under enforce at securelevel 2, and record exactly what
happens: does the relink fail on immutable files, are relinked libraries
refused as not listed, does the boot break?

How the alpha turned relinking off (read before planning):
`library_aslr=NO` in `scripts/alpha/site/etc/rc.conf.local`; a kernel relink
kit that does nothing (`make-release.py`, `noop_relink_kit`); and
`rm -rf /usr/share/relink/usr` in `install.site`. "Back on" therefore means
undoing exactly these three, and nothing else: no flag, no list entry and no
mode is changed by hand.

What the sources say will happen (written down before the run, so that the
run can contradict it):
- `/etc/rc` 8.0 runs `reorder_libs` at line 535 and waits for it at line
  551, before `rc.securelevel` at line 636; `init` raises the securelevel only
  after `rc` (`sbin/init/init.c`, line 1096). So libraries are relinked at
  securelevel 0 with vexec `off`.
- `install(1)` turns off the immutable flags of its target before the rename
  and ignores the result (`usr.bin/xinstall/xinstall.c`, lines 391 to 393). At
  securelevel 0 that succeeds. Prediction: the relink does not fail on
  immutable files; the relinked files replace the listed ones and are left
  without `schg`.
- vexec tests "not immutable" before it hashes (patch 0101, `vexec_check`).
  Prediction: once enforce is on, every dynamically linked program is
  refused, first as "not immutable"; if the relinked files are then flagged,
  as "not listed".
- `reorder_kernel` runs after `rc.securelevel`, at securelevel 2, and installs
  with `install -F -m 700 bsd /bsd`. `/bsd` is neither listed nor flagged
  (third audit 1.3). Prediction: with a real kit the kernel is relinked and
  replaced, unrefused, and the next boot runs a kernel the release never
  signed.

| ID | Step | Expected | Recorded |
|---|---|---|---|
| R9-M0 | **Positive control.** Unchanged trial image, normal boot (throwaway layer) | Login reached; `pukara-kctl vexec-status` shows `mode=enforce`; securelevel 2; the relink targets (`ld.so`, libc, libcrypto, the 12 relinked programs) have their listed hashes and `schg`; no `reordering:` on the console | console log, probe output |
| R9-M1 | Single-user, `--persist`: remove the `library_aslr=NO` line; restore `/usr/share/relink/usr` from `base80.tgz` (members checked against the set) | Changes recorded as a diff; flags and hashes of the targets unchanged | probe output |
| R9-M2 | Normal boot, `--persist` (the result is kept for M3) | Console shows `reordering:` and its result; then either login, or no login | console log; probe output if login is reached |
| R9-M3 | Single-user: hashes and flags of the targets against the list; `/var/log/messages` (vexec lines, reorder lines); then flag the relinked files `schg` and put `library_aslr=NO` back, so that the next boot does not relink again | Evidence of what M2 did | probe output |
| R9-M4 | Normal boot: the relinked files are now immutable but unlisted | Refusals with the reason "not listed" (if the prediction holds) | console log |
| R9-K0 | Builder job: the prototype kernel's objects packed as a relink kit (`Makefile makegap.sh ld.script *.o`, as the kernel's own `update-link` target does), for `GENERIC.MP` | A `kernel.tgz` whose `GENERIC.MP` matches the image's kernel configuration and carries `+prototype` in its version | job log |
| R9-K1 | On a fresh layer (the trial's image reset to the alpha image): single-user, `--persist`: the kit as `/usr/share/relink/kernel.tgz`; `library_aslr` stays `NO` | `/bsd` hash and `/var/db/kernel.SHA256` recorded | probe output |
| R9-K2 | Normal boot, `--persist`; wait for `reorder_kernel` to end | `relink.log`; refusals (if any); `/bsd` hash before and after | probe output |
| R9-K3 | Normal boot again (throwaway) | Which kernel runs (`kern.version`, hash of `/bsd`); vexec still enforcing (a changed copy of a listed program refused with EPERM and the counter rising; the unchanged program runs: positive control) | probe output |

The measurement is not a pass or fail of the option. It decides three claims,
each TRUE or FALSE with its evidence:
- **C1** "the relink fails on immutable files": TRUE if the targets keep their
  listed hashes and `schg` after M2; FALSE if they changed.
- **C2** "relinked libraries are refused as not listed": TRUE if the kernel
  logs `vexec: refused ... not listed` for a relinked library, and the
  counter rises; the reason actually logged is recorded either way.
- **C3** "the boot breaks": TRUE if no login prompt appears within the
  session's timeout, or login is reached but the system cannot run
  dynamically linked programs; recovery steps recorded.
- **C4** (kernel) "reorder_kernel replaces `/bsd` under enforce at securelevel
  2": TRUE if the hash of `/bsd` changes in K2 and the K3 boot runs it.

Timeouts are scaled (`--timeout-scale`); a session that does not reach login
is recorded with its console log, not retried blindly. QEMU's TCG aborts are
retried once and recorded.

## Positive controls
- R9-M0 for the measurement (the unchanged image boots and enforces).
- R9-K3's unchanged-program run beside the refused changed copy.
- R9-PC for the paper application.

## What cannot be tested here, and why
- **A TPM driver and the signed relink stage of decision U:** neither exists
  (OpenBSD's `tpm(4)` has no command interface, plan 14). BLOCKED.
- **A builder with hardware virtualization:** this host has none (trials
  README). The cost of building and testing under TCG is taken from the
  alpha's logs and this trial's runs. BLOCKED for the claim itself.
- **arm64 and riscv64 builders:** not tried (plan 06: "slow and has not been
  tried"). NOT RUN.
- **KASAN and syzkaller on OpenBSD:** do not exist here. NOT RUN.
- **The business's own machines:** not available. Whether they are all amd64
  is unknown and stays an open fact for R9-T1.
