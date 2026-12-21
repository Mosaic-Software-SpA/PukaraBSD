# 01 Threat model & security policy
**Scope:** THREAT_MODEL.md, defaults policy, decision log.
**Upstream:** OpenBSD "secure by default" philosophy.
**Lessons:** mitigations decay unless owned (see openbsd-lessons: retguard upkeep).
**Decisions (most secure):** default-deny; every new feature needs a threat-model entry and an off-by-default stance if it adds exposure.
**Compat plan:** n/a. **Tests:** doc review gate on PRs touching security-relevant paths.
**Exceptions to the founding rules, D1 to D10 (decision BN, 2026-12-01: option 1; an operator may switch the approval off for a machine).**
1. **Two levels, both visible.** In the project, an exception is itself an entry in the decision list: which rule, why, what it exposes, and when it is looked at again. On a machine, departing from a default is an approved operation (plan 26), recorded in the audit log and shown whenever the system reports its state, for as long as it lasts. For: no rule is weakened silently, in the project or on a machine; this is compatibility by opt-in, as the threat model says. Against: ceremony for small things. **Chosen.**
2. **Project level only; a machine cannot depart from the defaults.** For: every installed system is the same. Against: hardware and uses that need an opt-in become unsupported, which the threat model does not intend.
3. **No process; each exception is argued in review.** For: no overhead. Against: exceptions pile up unseen, which is how defaults decay.

What the operator may switch off (decision BN, corrected on 2026-12-01). The approval for departing from a default on a machine can be switched off, at setup or in the machine's configuration. The decision was first recorded as offering option 2, a machine that cannot depart from the defaults at all. That was a misreading, and option 2 is not offered. The switch is on unless the operator turns it off. With it off:
- a departure from a default needs no approval;
- the departure is still recorded in the audit log and still shown whenever the system reports its state, and so is the switch itself, for as long as it is off;
- only the operator, outside every cell, can make a departure, as before. The switch removes a check on the operator and gives a cell nothing;
- it covers departures from defaults only. The approval of what an agent asks for (plan 26) is a different mechanism, and this switch does not touch it.

What it gives up: with the approval off, holding root on the host is enough to weaken the machine, and the approval key is no longer needed for it. The question at setup and the manual describe both settings and say this plainly.

How the switch is changed after setup (decision BU, 2026-12-01: option 1). Options considered. At setup the installer asks (decision AP), whichever option is taken.
1. **Switching it off is itself an approved operation, through the approval path in force; switching it on again needs no approval.** Changing the approval path already works this way (plan 26). For: the one act that removes the check needs the approval key, by default a hardware key with its PIN and a touch, which a stolen root shell does not have; it works on a machine nobody can walk up to; tightening is never held up. Against: an operator who has lost the key cannot switch it off except through recovery (decision AA). **Chosen.**
2. **Only from the physical console in single-user mode,** as recovery is in decision AA. For: no path from the network or from a cell. Against: someone has to be at the machine; on a rented machine the console is the provider's web console, guarded by a login at the provider.
3. **A line in a configuration file that root may edit.** For: the simplest, and the plainest reading of "in its configuration". Against: root on the host is then enough to remove the approval, so the approval stops only those who could not have removed it. The record still shows that it was done.

**The decision rule's two lists (decision BZ, 2026-12-08).** The rule in the [decision list](README.md) calls an option fit when a person can do each task on the daily-work list with it, and one maintainer can keep it up within the maintenance budget. Both lists below are seeds, written by the trial from the third audit's sections 3 and 6.5.

Whether the seeds may be used (decision CT, 2026-12-08: option 1). Options considered.
1. **The seeds stand as the working lists. The budget has no numbers, and until the maintainer sets them no option is unfit by cost.** For: the rule can be used now; with no number to weigh against, the more secure option stands in every comparison; a task on the list still rules an option out only by a recorded test on a named machine. Against: the list was written by an agent from the audit and may not be the business's real work; an option that one person cannot keep up is found by doing it, not beforehand. **Chosen.**
2. **Wait for the maintainer's correction before the rule is used.** For: the lists are the business's own. Against: the rule decides nothing meanwhile, and BE, BX and D8 stay unread.
3. **Set the budget's numbers now from the alpha's measured costs.** For: costs can be compared at once. Against: numbers from an emulated build host would reject options for costs that hardware virtualization removes, and a number is what makes a choice less strict.

The maintainer corrects either list by a dated revision of CT.

*Daily-work list.* Each task is a test, done on a named machine:
1. Read and write mail; browse the web; take a video call in the browser with a camera and a wired or USB headset.
2. Write office documents and spreadsheets; read PDF files; keep passwords in a password manager.
3. Work on code in one's own environment, with the person's own tools and network access; run an agent on a task and review what it produced.
4. Carry a laptop between rooms with the lid closed, and continue the session; join Wi-Fi.
5. Copy files to and from a USB disk; back up to an external disk.
6. Install a tool needed for the day's work without stopping other people's agents.
7. Receive security fixes without reinstalling.

Decisions CD and CF do not meet tasks 6 and 4. Each row says what it gives up and what would bring the other option back.

*Maintenance budget.* The numbers are the maintainer's to set. Until they are set, the alpha's measured costs are the reference: one architecture, an image build of about 6.5 minutes and a boot test of 5 to 7 minutes under emulation.
1. Time from the publication of an upstream fix to a signed fix on staff machines ([second audit](second-audit.md), finding 33).
2. Architectures and package sets built, signed and tested for each release and each erratum.
3. Manual steps and reboots for each release, each erratum and each new tool.
4. Lines of code we carry that upstream does not maintain.

**Cuts (decision CG, 2026-12-08).** A cut is a part of the plans set aside so that one maintainer can carry the rest. Each cut names what it removes, what it accepts, and the condition that ends it. A condition is met only by a recorded test on a named machine, with its run stamp, and the maintainer records the end of a cut as a dated revision of decision CG. A cut does not grow: anything more set aside is a new cut, recorded the same way.

*Promoted.* A prototype is code written under the alpha's rule that it is never merged as it is. It is promoted when it, or code written again from it, is merged into `main`, is signed with any key other than a throwaway test key, or runs on a machine of the business other than the test host. It is promoted only after:
- syzkaller has descriptions for every system call, `ioctl` and `sysctl` it adds or changes;
- it has run under syzkaller on the sanitizer kernel for the time plan 22 sets, with every crash in its code fixed and kept as a reproducer (decision DA: seven days of the test host on the code as promoted, starting again after a change to it);
- plan 22's harnesses cover every parser it adds;
- the other promotion conditions on record are met: the security work of decisions CI to CQ, and the review of decisions AZ and CR.

| Cut | Removes | Accepts | Ends when |
|---|---|---|---|
| 1. amd64 only | arm64 and riscv64 in tier 1; their builders and test guests; every protection ported three times; second-audit finding 35 and the V and J exceptions of finding 36 | arm64 and riscv64 machines get no tier-1 protection; an amd64 assumption inside a protection is found only when an architecture returns | for arm64: the business has an arm64 machine it wants in tier 1, a builder and a test guest for arm64 run every gate, and its TPM path exists or is recorded as an exception to D9; for riscv64: in addition, plan 17's gate passes |
| 2. Sanitizer at promotion | the sanitizer kernel and fuzzing as a step before anything after them is written (AN) | sanitizer findings arrive after more code is built on the bug; prototypes are written without it, as the alpha's were | not a cut of work; it ends if a promoted prototype is found to have skipped the gate, and then the step returns before writing |
| 3. No relinking | U, BA and BW; the pool; the twelve relinked executables of second-audit finding 9 | the kernel, `ld.so`, `libc`, `libcrypto` and the twelve executables have the release's layout on every machine: one leaked address gives an attacker every other address inside that object, and a kernel exploit built against the release's `/bsd` needs no offsets for each machine | a TPM 2.0 driver that, on a named machine of the business, creates a key, signs with it and refuses to sign once early boot has ended, shown by the boot test; and the loader verifies the kernel (CQ). The pool may return earlier, as its own dated revision, once the loader verifies the kernel |
| 4. A machine the business has as builder | the dedicated, bought hardware of X before the first signed release | the builder shares a history with the machine's former use; one fewer machine for daily work | AY allows the purchase |

**Exceptions in force (decision BN).** Decision CH (2026-12-08) records two, both made because nothing can be bought (AY): approval keys kept in software in place of FIDO2 keys (AJ, D4), and an internal release class signed with a key kept in software in place of a production release key on a token (AA). What they expose and the conditions before any use are in the row and in plan 23. Neither is in use yet.

When they end (decision CU, 2026-12-08: option 1). Options considered.
1. **Each exception ends 90 days after its first use on a staff machine, or when tokens are bought if that is sooner. Going on needs a new dated entry in the decision list that says why; each approver's software key is then replaced, not extended.** For: a copied key is good for 90 days at most; the question comes back four times a year; the trial's verifier already refuses a software key whose validity runs past the record's end. Against: with no purchase in sight the entry is renewed again and again; each renewal is a release and a reboot, since the approvers' file is immutable and listed; 90 days is a chosen number, not a measured one. **Chosen.**
2. **A fixed date, 2027-06-30, as in the trial.** For: one date, fewer renewals. Against: a copied key is good for up to seven months, and the time runs before the first use.
3. **Until tokens can be bought.** Against: no end date, which decision BN and the rule do not allow.

**How the budget's numbers are set (decision FL, 2026-12-10: option 1).** Options considered, recommended first.
1. **Measured first.** The numbers are set after the first three errata have been carried to a signed fix on the builder (decision X), from the times recorded then. Until that day CT stands, and no option is unfit by cost. For: the numbers come from a recorded test, as the rule asks; nothing is made less strict on a guess. Against: no brake on cost until then; an option that one person cannot keep up is found by doing it. **Chosen.**
2. **Provisional numbers now, set by the maintainer:** hours a week for this system, and the most architectures, manual steps and carried lines. They are revised when measurements exist. For: the rule can reject an option for its cost at once. Against: they are guesses, and a number is what makes a choice less strict (CT).
3. **No numbers.** For: nothing to set. Against: the fitness test of BZ never has a cost side.

The daily-work list is the maintainer's to correct and has no options: the question was whether its seven tasks are the business's real work. **Revision of 2026-12-11:** the maintainer confirmed the seven tasks; the list stands unchanged. Two of today's decisions touch tasks on it, and no test on a named machine has been made of either: a USB disk (task 5) is mounted on a directory in `/mnt` with `noexec`, `nosuid` and `nodev` (GC, GK), and the kernel has no wireless drivers (FK), so joining Wi-Fi (task 4) is not possible on it as it is. **Tried on 2026-12-12 on the stage 1 image under QEMU, not on a named machine.** Task 5: a USB disk with a FAT file system is mounted on a directory in `/mnt` with the three options, files copied both ways keep their SHA-256, the host reads what the guest wrote, and the disk is unmounted; without the options, on `/home/x` or two levels into `/mnt` the mount is refused and logged; a `tar` of `/etc` onto an FFS disk and back compares equal (`dump` ran; its restore was not tried). A new file system cannot be made at securelevel 2 (`newfs`, `newfs_msdos` and `fdisk` are refused the raw disk), so an external disk is prepared elsewhere or in single-user mode. The image has no ordinary user, and an unprivileged user can neither mount nor write a FAT disk root mounted: how a staff user gets a disk mounted is not designed. Task 4: suspend could not be tried (the emulator did not enter the sleep state; `apmd` is not enabled on the image), and Wi-Fi is not possible. A wired card: with `/etc/hostname.vio0` holding `inet autoconf`, made immutable, the boot passes the check of `/etc` and the interface has an address; the file must be immutable or the next boot stops, and the gate `check-listening.sh` then fails on the DHCP client's socket (udp port 68). The firewall rules are OpenBSD's default: no network policy is built ([plan 09](09-networking-stack.md)).
