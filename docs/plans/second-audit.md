# Second audit

Audit of the plans, the decision list and the scripts on 2026-12-01, after decisions A to BX. The [pre-build audit](pre-build-audit.md) of 2026-11-30 is the first.

**How it was done.** Four reviewers that had taken no part in writing the plans each read one slice: the boot chain and keys; cells and approvals; the decision list with the kernel and process plans; the scripts. Each was asked to find attack paths, contradictions, claims the source contradicts, and mechanisms that rest on something never specified. Every finding below was then checked again against the plan text and, where it makes a claim about OpenBSD, against the local `openbsd-src/` clone at [`5da2b32c6c`](https://github.com/openbsd/src/tree/5da2b32c6c831b22e0ebcca32dd58184789e4fc9). Source paths below are in that tree. Where a fact could not be checked here (the UEFI and TPM specifications, behaviour of the repository host), the finding says so.

**How to read it.** Each finding gives the problem, the evidence, and options with the security-first recommendation first. Nothing here is decided until it appears in the [decision table](README.md). All are now decided (finding 41 is a list of corrections): finding 5 on 2026-12-08 (CB) after its options were tried, finding 10 on 2026-12-08 (CV), and the others on 2026-12-09 (DC to EN), when the maintainer took the recommended option of each. Each finding carries its mark below. Findings marked *corrected* were errors of fact; the plans were corrected in the same commit as this file, and what remains is the choice the corrected fact raises.

**Outcome.** 41 findings in the plans: 7 high, 28 medium, 6 low. All of these are in the design; no operating-system code exists yet. Seven were errors of fact and are corrected (8, 9, 16 in part, 17, 31 in part, 35 in part, 41); every one of the 41 carried a choice when this was written. Section 5 covers the scripts, where 19 findings were confirmed and fixed.

| | High | Medium | Low |
|---|---|---|---|
| 1. Boot chain, keys and integrity | 1, 2, 3, 4 | 5 to 12, 14 | 13 |
| 2. Cells, the broker and approvals | 15, 16 | 17 to 27 | 28, 29 |
| 3. Process and release | 30 | 31 to 34 | |
| 4. Architectures and hardening claims | | 35 to 38 | 39, 40, 41 |

## 1. Boot chain, keys and integrity

### 1. The relink stage runs `make` and `sh` over files nothing verifies, while the machine key is usable (high)
**Decided on 2026-12-09: option 1 (decision DC).** It waits with U (decision CG).
Decision U says the relinker "verifies every input" against a signed manifest, links, and signs with the machine's TPM key ([plan 14](14-boot-chain.md)). The relink kit is defined as "objects, linker script, makefile", and OpenBSD's relink is `make` run by a shell script. That `make` reads files which are not in any release and so are in no manifest:
- `libexec/reorder_kernel/reorder_kernel.sh:68-70` runs `make newbsd`, `make reconfig`, `make newinstall`.
- `sys/arch/amd64/conf/Makefile.amd64:11` includes `bsd.own.mk`, and `share/mk/bsd.own.mk:7-8` includes `/etc/mk.conf` if it exists. A line `VAR != command` in it runs a command while the file is parsed (`usr.bin/make/parsevar.c`).
- `Makefile.amd64:368` applies `/etc/bsd.re-config` to the linked kernel with `config -e` before it is installed. `sys/arch/amd64/conf/GENERIC:50` has `acpidmar0 at acpi? disable`, so the IOMMU gate of decision AC is the kind of setting this file flips.

Attacker: root on a running system writes either file. The next boot runs their command in the stage that can sign, or has an altered kernel signed. This defeats "nothing running later, including root, can sign".
1. **The relinker is one purpose-built program: no `make`, no shell, no environment, and only inputs named in the signed manifest (recommended).** `bsd.re-config` is dropped, or becomes a machine-local entry that needs an approval (finding 10). Any other file the stage would read must be listed or absent. For: the signing stage executes nothing that a running system could have written; small enough to read in full. Against: new code in the boot chain, to be kept in step with the kernel's link line at each release merge.
2. **Keep `make`, verify the makefiles, and run it with `MAKECONF` pointing at an empty verified file and a fixed environment.** For: less new code. Against: `make` and the shell stay in the signing stage, each with many ways to read a file; one missed include undoes it.
3. **No relinking on the machine (the pool of decision U everywhere).** For: no signing stage at all. Against: gives up per-machine layouts, which decision BA kept.

### 2. The "early boot" state that the machine key is bound to is not defined (high)
**Decided on 2026-12-09: option 1 (decision DD).** It waits with U (decision CG).
Plans 14 and 08 say the key "is usable only during an early-boot stage; a PCR is extended afterwards", and that disk keys are later sealed "to measured boot state". No text says which measurements the key's policy names, which code extends the PCR, or what happens when the relinker fails before it does. Today a failed relink prints "(failed)." and the boot goes on (`etc/rc:268-272`). The kernel is new at every boot, so a policy cannot name its digest in advance; and a policy that leaves the kernel out lets every kernel the bootloader accepts reach the key, the release-signed recovery kernel included (finding 4). Decisions U, BA, BW and K, and later TPM sealing (AF), rest on this. TPM behaviour here is from general knowledge; nothing was checked against the specification or on a TPM.
1. **Bind the key to the firmware, the bootloader, the verifying keys and the kind of boot (normal or recovery), not to the kernel's digest. The kernel extends the lock PCR at one fixed point before it starts any process, and a relink that fails stops the boot (recommended).** For: a recovery boot measures differently, so the key is out of reach there; fails closed; nothing to re-seal at each boot. Against: every normal kernel that verifies holds the key until the lock point, so rollback protection (finding 3) carries more weight.
2. **Re-seal at every boot to the digest of the kernel just linked.** For: only that exact kernel reaches the key. Against: a power cut between sealing and writing the kernel leaves a machine that cannot boot without recovery; more TPM traffic at each boot.
3. **No sealing and no machine key on machines that relink; use the pool.** For: nothing to specify. Against: the same loss as option 3 of finding 1.

### 3. Nothing stops a rollback to older code that still verifies (high)
**Decided on 2026-12-09: option 1 (decision DE).**
"Rollback protection tests" appear in plans 14 and 15 with no mechanism. The only floor is inside an option that is still open ("a lowest accepted kernel number", plan 14) and covers the machine-signed kernel alone. The bootloader also accepts any release-signed pool or recovery kernel; manifests and package lists carry no number; "short-lived" release keys have no stage that checks expiry, and a bootloader has no trusted clock. Upstream gives no help: the stock bootloader switches to `/bsd.upgrade` when root leaves one (`sys/stand/boot/boot.c:80-83`). Attacker: root, someone who writes the disk while it is off, or the update channel puts back a release with a known hole, and it verifies at every stage. The transparency log named in plans 15 and 23 has no design either: nothing says who runs it or whether the updater checks it.
1. **Every signed object carries a release sequence number: bootloader, kernels, manifests, package lists and the standing policy. The floor is kept in TPM storage that only early boot can write; the bootloader, the kernel and the updater refuse anything lower. The floor rises only after a boot on the new release has succeeded (recommended).** For: one rule for every stage; raising the floor late avoids a machine that cannot boot after a power cut. Against: needs the TPM; a release that turns out broken after the floor rose can only be replaced by a newer one.
2. **Signed expiry, checked by the updater against the system clock; the bootloader relies on option 1's floor.** For: also catches an update channel that withholds new releases. Against: a machine with a wrong clock refuses good updates or accepts stale ones. Best added to option 1, not used alone.
3. **Machines without a TPM are recorded as having no rollback protection** (an entry under decision BN). This is needed beside option 1 in any case, unless finding 40 settles that tier 1 requires a TPM.

### 4. Recovery contradicts the boot rule, has no authentication, and runs a kernel that can reach the machine key (high)
**Decided on 2026-12-09: option 1 (decision DF).** The console repair of decision CM becomes this recovery.
Decision AA puts recovery "only from the physical console in single-user mode". Single-user mode is entered by a boot-time override (`boot -s`, or a line in `/etc/boot.conf`), which plan 14 forbids "in secure mode", a mode never defined. In single-user mode `init` lowers the securelevel to 0 (`sbin/init/init.c:508-509`) and starts a root shell before `/etc/rc`, asking for a password only if the console is not marked secure. No plan says what the person at the console must prove. The FIDO2 standard for administration (AJ) therefore rests on the disk passphrase today, on nothing once TPM sealing unlocks the disk, and on the provider's web login on a rented machine (plan 01 says so for decision BN). The recovery kernel is, upstream, the ramdisk kernel: it offers a shell (`distrib/miniroot/dot.profile`) and is built without the stack protector and other mitigations (finding 37). Also inconsistent: plan 13's "a headless image enables key-only administration from provisioning data" against the console enrolment step and the rejection of prebuilt images in plan 19.
1. **Recovery is a separate boot that the bootloader measures as recovery, so the machine key and any sealed disk key stay out of reach (finding 2); it always asks for the disk passphrase, which TPM sealing never replaces for this path; and it can only re-enrol keys and reinstall (recommended).** For: console access alone gives neither the data nor the signing key; one small, defined set of acts. Against: a forgotten passphrase means reinstalling; someone must be at the console.
2. **Recovery means reinstall, nothing else.** For: no recovery path to attack. Against: losing both approval keys costs the machine's state.
3. **Console access is full authority, and that is stated as an exception under decision BN.** For: honest and simple. Against: on a rented machine the provider's login becomes the root of trust.

### 5. Nothing says how a protected file is ever updated (medium)
**Decided on 2026-12-08: option 1 (decision CB),** after the option trials ran all three.
Plan 02 sets securelevel 2; plan 07 makes system files immutable; plan 21 makes the kernel's list fixed while the system runs. At securelevel above 0 root cannot clear the system immutable or append-only flags (`sys/ufs/ufs/ufs_vnops.c:358-361`), and at 2 no disk device opens for writing (`sys/kern/spec_vnops.c:127, 161`). So on a running system a base file cannot be replaced, `installboot` fails (`usr.sbin/installboot/installboot.c:104` opens the disk read-write), immutable snapshot chunks cannot be pruned (finding 27), and append-only logs cannot be rotated (finding 14). Plan 26 also promises a mount that is "absent until an administrator installs such a runtime", although decision AB says no filesystem can be made after boot. The natural fit, OpenBSD's upgrade kernel, is root in a release-signed kernel that root can trigger (findings 3 and 4); the stock upgrader reads its verification key from the disk it is upgrading (`distrib/miniroot/install.sub:1733-1734`) and offers "Continue without verification?" (`:1783`).
1. **Updates are staged while the system runs and applied in early boot by the verified chain, before the securelevel rises: verified against the release key built into the verifying stage, never one read from the disk, with no way to continue unverified (recommended).** Pruning and log rotation happen in the same stage. For: no privileged writer exists on a running system; one place to get right. Against: a reboot for every erratum, and each reboot stops every cell (finding 33).
2. **Two system partitions: the update is written to the inactive one and the bootloader switches.** For: a failed update falls back; the running system is never half-updated. Against: the inactive partition must be writable at securelevel 2, which raw-disk protection forbids, so the write still happens in early boot; twice the disk.
3. **Flags on a defined subset only; load-time verification covers the rest.** For: fewer reboots. Against: a running root can replace files, and only the hash check stands between that and execution.

### 6. Who signs a release is stated four ways (medium)
**Decided on 2026-12-09: option 1 (decision DG).**
- "all artifacts signify-signed with offline root" (plan 15).
- "a manifest signed with the offline release key" (plan 14, stage 1).
- "Release keys are short-lived and are signed by an offline root" (plan 14, decision AI).
- "No release key is ever used on this builder" (plan 23), while step 1 of the order of work signs "under our keys" on that builder, before the key plan of step 2 exists (finding 34).

In addition: whether the release root "shares the firmware-link token" (plan 14) conflicts with that token being "used for nothing else" (decision AK); the "package keys" of decision BS have no stated origin; and `signify` has bare keys with one algorithm tag and no certificates (`usr.bin/signify/signify.c:43`), so "root signs a release key" needs a format we must define. Until this is one statement, no verifier's trust anchor can be specified.
1. **Three levels, written once in plan 14: an offline root on its own token, used only to sign release keys; one release key for each release, which signs that release's manifests, kernels and package lists and carries the release's sequence number; the verifiers hold the root's public half. The firmware-link key stays separate (AK). Step 1 uses throwaway test keys and says so (recommended).** For: a stolen release key is bounded to one release and revoked by the next; the root is used a few times a year. Against: a second offline token to hold, which decision AY defers, so until then the root is a software key under the same custody as the App key.
2. **Two levels: the release key is the root.** For: `signify` as it is. Against: the key that must stay offline is used for every erratum.
3. **Root and firmware-link key on one token.** For: one token. Against: contradicts AK; one PIN and one device stand behind both the firmware link and every release.

### 7. The Secure Boot key hierarchy is specified only as far as one signing key (medium)
**Decided on 2026-12-09: option 1 (decision DH).**
Decision AD says "our own Secure Boot keys, enrolled in each machine's firmware, with no third-party signing authority in the chain", and AK covers the key that signs the bootloader. Nothing names the platform key, the key-exchange key, the revocation list, what happens to the vendor keys a machine ships with, or a lock on the firmware's setup screen. If the vendor's defaults stay, a third party remains in the chain, commonly at RSA-2048, below the minimum of decision AI. With no revocation path, every bootloader ever signed stays bootable (finding 3). A search of `docs/` for these terms finds nothing. UEFI facts here are from general knowledge and were not checked against the specification.
1. **Plan 14 names each key, who holds it and on what; says that the vendor's keys are removed at enrolment; says how a signed bootloader is revoked; and requires a firmware setup password, set at enrolment (recommended).** For: the chain has no unnamed party. Against: removing vendor keys can stop option ROMs or firmware updates from loading on some machines; this must be tried on each supported machine.
2. **Keep the vendor's keys and add ours.** For: nothing breaks. Against: contradicts AD and the minimum strength; any bootloader the vendor's authority has signed boots.

### 8. Decision AI says every link after the firmware is Ed25519; the link made on the machine is not (medium, corrected)
**Decided on 2026-12-09: option 1 (decision DI).** It waits with U (decision CG).
Plan 14 named "the bootloader verifying the kernel" among the Ed25519 links and gave "its verifier is small enough for a bootloader" as a reason. Decision BA has the machine's TPM key sign the relinked kernel, and the same plan says that key is "ECDSA P-256 where the TPM offers it, otherwise RSA of 3072 bits or more". A TPM does not sign with Ed25519 as a rule (general knowledge, to be confirmed with the driver). Decision AX, the exception that covered this, was withdrawn with the words "no exception is needed". The wording of AI in plan 14 and in the table now says which links are Ed25519 and that the machine's link is not. What remains is a choice:
1. **The TPM key signs a statement naming an Ed25519 key made for that boot; that key signs the kernel and the record and is then discarded. The bootloader checks one TPM signature over a small fixed statement and Ed25519 for everything else (recommended).** For: P-256 or RSA code in the bootloader handles one fixed-size input, not kernels; the record's format matches every other signed object. Against: one more key and one more step in the signing stage.
2. **The bootloader verifies P-256 and RSA signatures directly, as the corrected wording now says.** For: no extra key. Against: two more verifiers in the bootloader, RSA among them.

### 9. OpenBSD relinks twelve executables at boot as well, `sshd` among them (medium, corrected)
**Decided on 2026-12-09: option 1 (decision DJ).** It waits with U (decision CG).
Plan 14 and decision BW said three libraries are relinked. `etc/rc:242-259` also relinks every program that ships a kit under `/usr/share/relink` (`distrib/sets/lists/base/mi:3264-3293`): `sshd`, `sshd-session`, `sshd-auth`, `ssh-agent`, `httpd`, and `smtpd` with its six helpers. Each kit is unpacked and run as `sh install.sh` or `make -f Makefile.relink`, and the relink of the libraries executes its fresh output before any record could list it (`./test-ld.so ok` at `etc/rc:227`; the new `libc` through `LD_LIBRARY_PATH` at `:234-236`). Both approval and administration endpoints are `sshd` (decision AG). The fact is corrected in plan 14. What remains:
1. **Relinked executables stay, are linked by the program of finding 1 from manifest-listed objects with no script, and decision BW names them. The self-test runs only after the output's hash is in the record (recommended).** For: `sshd` keeps a layout unique to the machine; no script in the signing stage. Against: more for the relinker to do; a self-test that runs before listing is no longer possible.
2. **Only the kernel and the three libraries are relinked; the executables ship linked and release-signed.** For: least in the signing stage. Against: every machine of a release has the same `sshd` layout, a protection OpenBSD has today.

### 10. More machine-local files run commands or decide security than plan 21 lists (medium)
**Decided on 2026-12-08: option 1 (decision CV).** The machine-local class has no signature until the machine record exists; plan 21 records that gap.
Plan 21 lists the files a shell runs, plus `hostname.if` and `rc.conf.local`, and says stages 1 and 2 "stop a planted or altered file". These are unlisted, and each yields commands or authority at boot with no script or executable changed:
- `/etc/ttys`: `init` executes the command field (`sbin/init/init.c:1000`).
- root's crontab with `@reboot` (`usr.sbin/cron/entry.c:143`), run through `sh -c`.
- `/etc/boot.conf` (`sys/stand/boot/boot.c:77`); it can carry `boot -s` or `-c`.
- `/etc/sysctl.conf`, applied before the securelevel rises (`etc/rc:52, 511`).
- `/etc/pf.conf`, loaded at `etc/rc:555-556`; founding rule D8 rests on it.
- `/etc/rc.sysmerge`, sourced by the shell (`etc/rc:298, 669`), now added to plan 21's list.
- `/etc/mk.conf` and `/etc/bsd.re-config` (finding 1).
- Not checked in the source: `fstab`, `sshd_config`, `authorized_keys`, `master.passwd`, `doas.conf`, `syslog.conf`.
1. **Every file in `/etc` that is read before the securelevel rises, or that names a command, a key or a privilege, is put in one of three classes, in a table in plan 21: listed in the release; machine-local with an approved entry in the machine record; or required to be absent. A file in none of them stops the boot (recommended).** For: the claim in plan 21 becomes true; the table is the thing a reviewer reads. Against: every configuration change on the host becomes an approved operation and, under the open choice in plan 21, takes effect at the next boot.
2. **Verify only the files that are executed; state the rest as a known gap.** For: less friction. Against: root on a running system keeps a foothold across reboots through data files, which is what the integrity design exists to stop.

### 11. The machine-signed record and stored approvals can be replayed (medium)
**Decided on 2026-12-09: option 1 (decision DK).**
Decision BW widened the machine key to libraries and local entries, but the open choice in plan 14 anchors only the bootloader's check of the kernel. Nothing says how the kernel learns which key signed the record, or that the record carries a number. Under the recommended option of the open choice in plan 21, a stored approval is "the file's new hash together with the person's approval signature": as written it names no path, machine or sequence, so an approval for one file's content serves under another name, on another machine with the same key enrolled, and an old approval restores an entry that was withdrawn.
1. **The record names the kernel it belongs to and carries the counter of finding 3. An approval signs a statement, not a bare hash: purpose, machine identity, path, hash and a sequence number; early boot refuses a lower sequence than the last it accepted (recommended).** The statement is the one of finding 18. For: neither the record nor an approval is good anywhere but where and when it was made. Against: a counter to keep in the TPM; a machine identity to define.
2. **Rebuild the record from nothing at each boot, from approvals that are all re-checked.** For: no record to replay. Against: withdrawn approvals must then be remembered somewhere, which is the same counter.

### 12. Firmware and CPU microcode have no trust path (medium)
**Decided on 2026-12-09: option 1 (decision DL).**
Plans 11 and 16 say firmware is "hash-pinned, signed"; the licensing note makes it a "separate package"; decision BS makes package entries "valid only inside a cell". The kernel and the bootloader load firmware in the host's context: the bootloader reads microcode from `/etc/firmware/intel/...` and `amd/...` (`sys/arch/amd64/stand/efiboot/exec_i386.c:196-206`). Upstream, the installer schedules `fw_update` for first boot (`distrib/miniroot/install.sub:3010`), which fetches from `http://firmware.openbsd.org` under OpenBSD's key (`usr.sbin/fw_update/fw_update.sh:550-556`), not ours, and decision AP changes "only what the decisions require". The same gap covers the optional install sets of decision M (are their files release-listed or cell-only?).
1. **A firmware set that we sign, built from pinned upstream files, listed in the release manifest as host data and verified by the bootloader and the kernel before use; `fw_update` is removed from the installer (recommended).** For: nothing reaches the CPU or a device that the chain has not verified; no fetch at first boot. Against: we redistribute firmware, so each blob's terms must be checked first (licensing note); microcode fixes wait for our release.
2. **No runtime-loaded firmware in tier 1; the hardware list is cut to match.** For: nothing to verify. Against: no microcode updates, so known CPU flaws stay; few machines qualify.
3. **A third class of entry, "host data", for files that are loaded and never executed.** This is part of option 1 in any case; alone it does not say who signs.

### 13. The scope of the kernel's check is ambiguous (low)
**Decided on 2026-12-09: option 1 (decision DM).**
Plan 21: "Anything else does not run from a system path. Workspace files inside a cell are outside this check". "System path" is not defined, and the workspace filesystem allows exec. Read literally, a process outside any cell may execute a file an agent wrote there; only a rule for people ("The human does not execute workspace content from their own session", plan 26) stands against it.
1. **State the rule by who is running, not by path: a process outside a cell executes only listed hashes, from any path; a process inside a cell may also execute files of its own workspace (recommended).** For: no path is special; matches decision BX. Against: none found; it is what the plans mean.

### 14. The audit log's hash chain has no anchor and no checker (medium)
**Decided on 2026-12-09: option 1 (decision DN).**
Plan 21: "append-only tamper-evident log (hash chain), remote forwarding". A chain with no key and no outside anchor can be recomputed from any point, and cutting off its tail leaves no trace. Decision BG says so for the broker's journal and binds its head to a TPM counter; plan 21 does not for the log. Append-only flags cannot be cleared at securelevel 1 or above, so the log cannot be rotated while the system runs (finding 5). Plan 26 has the broker "deny further dispatch" on loss of the audit store, so a cell that floods exec events can stop approvals for everyone (finding 26). Where the log is forwarded, how the receiver is authenticated and what happens when forwarding fails are unstated.
1. **The head of the chain is bound to the same TPM counter as the broker's journal and, where a receiver is configured, to its signed receipt; a named tool verifies the chain; rotation happens in early boot; each cell has its own event budget, and a cell that exhausts it is stopped while the log stays writable for the others (recommended).** For: "tamper-evident" holds against root after a reboot and against a disk writer. Against: needs the TPM; without one the anchor is the remote receipt alone.
2. **Remote receipt as the only anchor.** For: no TPM needed. Against: a machine with no receiver configured has no anchor, and the default has none.

## 2. Cells, the broker and approvals

### 15. The egress proxy has no specification, and its one stated rule leaves ways to carry data out (high)
**Decided on 2026-12-09: option 1 (decision DO).**
The proxy is every cell's only exit and holds every credential, and it is not among the six interfaces specified before code (decision AO). Plan 26 gives one rule: "The proxy matches host and, where it holds a credential, path and method". Left open:
- A destination with no credential, such as a package mirror, is matched by host alone, so a cell can upload to it.
- Nothing says the proxy removes a credential the cell supplies. An agent steered by what it reads can send an attacker's own key to the allowed model API and upload the workspace to the attacker's account there.
- Matching path and method needs the proxy to end the TLS connection itself, which is never stated; without that only the host name is visible.
- The proxy resolves names from a position that can reach the approval endpoint; no rule refuses loopback or the host's own addresses.

The [agent isolation survey](../research/agent-isolation-survey.md) records that a custom proxy was the component that failed in another project's most serious incident.
1. **The proxy becomes a seventh specified interface, with these rules: it always ends TLS and verifies the far side; it removes every credential a cell sends and adds the cell's own; method and path are matched for every destination, and mirrors are read-only; an address that resolves to loopback, link-local, private or the host's own range is refused; credentials are held for each cell separately (recommended).** For: closes each path above; the rules can be tested one by one. Against: the proxy sees all traffic in the clear and so is part of the trusted base in full; tools that pin certificates will not work through it.
2. **Host-name matching only, without ending TLS, and say that data can leave to any allowed host.** For: a much smaller proxy. Against: founding rule D8 then holds only against destinations not on the list; credentials cannot be substituted at all.

### 16. A VM cell, the default on amd64, has no defined way to reach the broker or hand over an export (high)
**Decided on 2026-12-09: option 1 (decision DP).**
Plan 26: the broker identifies a requester "by its cell label, from the kernel". A request from inside a guest carries no host label. The guest's network has "no route except to the egress proxy", so a broker listener there contradicts that rule; reading the disk image from the host contradicts decision AE ("the host never parses file requests from a guest"). Upstream runs every VM process as one user (`usr.sbin/vmd/vmd.h:53`, `_vmd`), so "one user ID per cell", per-user quotas and pf's user matching do not tell VM cells apart on the host. The kill switch and the accounting act on labelled processes and do not see into a guest. Plan 18's device list ("block, network and SCSI devices only") also left out the serial console on a host pty and the `vmmci` control device; that sentence is corrected.
1. **Each VM's process runs inside a host cell of its own, with its own user ID and label, so the caps, the kill switch and pf apply to it from outside; the guest reaches the broker through a second virtual network interface that carries only the broker's protocol, and the request's identity is the interface it arrived on (recommended).** For: nothing new in the device model; identity comes from something the guest cannot choose; host-side controls work on VM cells as on others. Against: `vmd` must start each VM under a different user and label, a change to its privilege separation; the broker parses network input from a hostile guest.
2. **A per-VM socket held by `vmd`, relayed over the serial port.** For: no network path to the broker. Against: `vmd` becomes a relay for hostile bytes, in the process that also holds the VM.
3. **A new control device.** For: a clean channel. Against: reverses "no new device model" (plan 18) and adds host parsing of guest requests at the device layer.

### 17. "`unveil` does not survive exec" is false in the configuration the plan prescribes (medium, corrected)
**Decided on 2026-12-09: option 1 (decision DQ).**
Plan 26 gave this as the reason for the first kernel change and the exception to decision E. `sys/kern/kern_exec.c:657-668`: `unveil_destroy` runs at exec only when no execpromises are set. With execpromises set, which plan 26 requires for every cell, the unveil list and its lock are kept across exec, and they are copied at fork (`sys/kern/kern_fork.c:251`, `sys/kern/kern_unveil.c:196-200`); a locked list refuses further calls (`sys/kern/vfs_syscalls.c:963-969`). So a launcher that unveils, locks, sets execpromises and execs can confine the files of an unmodified tool today. Plan 26 and the [jails exploration](../research/jails-exploration.md) are corrected. Decision S has other grounds that stand (process visibility, signals, descriptor passing, pf and accounting by cell), so the label is still needed; what is open is how much of the file rule is new kernel code:
1. **File confinement is stock `unveil` under the pledge ceiling; the label adds only what `unveil` lacks, and finding 25 decides what that is (recommended).** For: the least new kernel code, in line with decision E; the code is OpenBSD's and maintained there. Against: `unveil` remembers directories as they were when it was called (`unveil(2)`), and a cell that may create files in a parent directory can move a directory aside (reasoned from the manual, not tested).
2. **The label carries its own path rules, checked at every lookup.** For: rules by cell, independent of what a process did before exec. Against: a second path-rule mechanism in the kernel beside `unveil`.

### 18. What an approval signature binds is less than the plans assume (medium)
**Decided on 2026-12-09: option 1 (decision DR).**
Plan 26: "The human approves by signing the request digest", yet "the user can deny or approve a smaller count", so the count and the expiry are chosen after the request exists and are not said to be signed. The binding list names no machine, no broker instance and no fresh value from the broker: a signature for an identical request verifies on a second machine that has the same key enrolled, and again after a reboot that "voids" approvals. Signatures are kept in a log that is forwarded off the machine. `ssh-keygen -Y sign` separates purposes only by a namespace string (`usr.bin/ssh/sshsig.c`); none is fixed, and decision BC plans commit signing on the same kind of key.
1. **The signed statement is defined in the broker protocol: a namespace fixed for approvals; the machine's identity; the broker's boot count and a fresh value it chose; the request digest; the approved count; the expiry; the binding mode. One key for each role: approval, administration and commit signing never share a key (recommended).** For: an approval is good once, on one machine, for one boot; a signature made for one purpose cannot serve another. Against: three keys on each token, and tokens hold a limited number.
2. **Sign the digest only, and put count, expiry and machine into the request before it is hashed.** For: simpler. Against: the person can then not approve a smaller count, which plan 26 promises.

### 19. Nothing keeps root from changing the broker's own state, so decision BU's guarantee has no mechanism (medium)
**Decided on 2026-12-09: option 1 (decision DS).**
BU: "the one act that removes the check needs the approval key ... which a stolen root shell does not have". The switch, the enrolled approval keys, the approval path in force and the binding mode are the broker's state, and no plan says where they live. If they are ordinary files, a root shell edits them, or traces the broker. If they carry system flags at securelevel 2, the broker's own worker cannot change them either. Plan 26 itself lists "a compromised broker" as defeating the boundary. Plan 21 saw the same problem for machine-local files and left it open.
1. **The broker's state is a signed object in the machine record: each change carries an approval signature (finding 18), is checked in early boot, takes effect at the next boot, and has a sequence number against rollback (recommended).** For: BU holds as written, against root on a running system and against a disk writer; one mechanism with finding 11. Against: a reboot to enrol a key or change a path; needs the TPM.
2. **Every consumer verifies the signed state itself at run time, with no reboot.** For: changes take effect at once. Against: the verifying code runs as a process that root can replace or trace unless it is in the kernel.
3. **Withdraw the claim: on a running system, root is the operator.** For: honest; nothing to build. Against: BU and half of BN then say less than they appear to.

### 20. Decision BF's closed list leaves out every operation an operator needs (medium)
**Decided on 2026-12-09: option 1 (decision DT).**
BF fixes six operations and says "Everything else is refused". Other decisions rely on approved operations that are not among them: changing the approval path (Q), turning on the second mechanism (BH), choosing a binding mode (BI), departing from a default (BN), switching that approval off (BU), listing an operator's script (BX), changing a machine-local file (BR), changing a protected workspace file (plan 26), authorising a device (plan 16), enrolling an approval key, installing a standing policy, bringing content into a cell, and the kill switch. Listing a script by its hash approves code whose effect the arguments do not name, which is what BF rules out.
1. **Two classes, both closed lists: operations a cell may request (BF as it is), and operations only an operator may request, from the approval session, never from a cell. The second list is written out in plan 26; an operation that approves code by hash is marked as such and shows the code (recommended).** For: every approved operation the plans mention has a place; a cell still cannot ask for anything outside BF. Against: the second list is long, and each entry needs a worker.
2. **No host scripts and no machine-local shell files at all (option 3 of the open choice in plan 21); the rest are added as typed operations.** For: no operation approves code. Against: an operator can configure only what an operation exists for.

### 21. The standing policy has no named key, no protection against rollback, and no counts (medium)
**Decided on 2026-12-09: option 1 (decision DU).**
Plan 26: "A policy file signed offline states what cells may do without asking." The key plan lists no policy key, and approval keys are online tokens. Nothing stops an older, wider signed policy from being put back. The format has allow rules with "no ... matching beyond exact values and listed sets", so an allowed operation has no count or rate, against founding rule D4 and plan 26's own "Avoid 'always allow' and rate-limit approvals". Nothing says an export or an egress addition may never be allowed by policy, although decision AQ requires a person to review every export.
1. **The policy is signed by an administration key (AJ) enrolled in the broker's state (finding 19); it carries a version, and the broker's journal refuses a lower one; every rule has a count and a period; export, egress additions and every operator operation (finding 20) can never be allowed by policy (recommended).** For: the "allow without asking" path has a root, a floor and a ceiling. Against: a policy change needs a token; rules are longer to write.
2. **No standing policy in the first version: every cross-boundary operation is approved.** For: nothing to specify or attack. Against: approval fatigue, which plan 26 names as a risk in itself.

### 22. For an export, what is shown is not tied to what is signed, and the trusted display carries text the agent chose (medium)
**Decided on 2026-12-09: option 1 (decision DV).**
Plan 26: "the human reads the diff in a viewer ..." and separately signs a digest; nothing ties the two or says in which session the viewer runs. Approval path 3 "never falls back to approving an opaque hash", so it cannot approve an export unless the device shows the whole diff. The approval session is plain text, so diff lines, file names, commit messages and host names appear in the same stream as the broker's prompts; a diff line can imitate the end of the diff and the start of another request. Whether "control characters and terminal escape sequences" covers Unicode direction overrides and look-alike letters in a host name is not stated.
1. **The broker itself displays the content whose digest it asks to be signed, in the approval session; text an agent supplied is framed, length-prefixed and limited to printable ASCII with everything else shown as visible escapes; the broker's own prompts use a marker that cannot occur inside a frame (recommended).** For: what is read is what is signed; no agent text can pass for a prompt. Against: file names and messages in other scripts are shown escaped; long diffs are read in a plain pager.
2. **A separate viewer, with the digest shown in both places for the person to compare.** For: a richer viewer. Against: relies on a person comparing digests, which people do not do reliably.

### 23. Approval path 2 names no authentication, and paths 2 and 3 conflict with the key standard (medium)
**Decided on 2026-12-09: option 1 (decision DW).**
Path 2 (the reserved console screen) says how the screen is reached, not who is at it; no key is involved, so no signature goes in the audit log. A hostile USB keyboard, which the threat model includes and the class allow-list admits, can send the key sequence and the confirmation. Upstream already has an ioctl that injects keyboard events (`WSMUXIO_INJECTEVENT`, `sys/dev/wscons/wsmux.c:397-408`), so "no process can synthesize" is new work. Adding a token there would need host-side token support, which plan 23 says is not needed. Path 3's "phone or display token" is not a FIDO2 key, against decision AJ ("A token without FIDO2 cannot be an approval ... key").
1. **Path 2 only displays; the approval is still a FIDO2 signature made as in path 1. Path 3 is offered only for devices that hold a key meeting AJ. The injection ioctl is removed from the kernel, or refused once the securelevel has risen (recommended).** For: every approval, by any path, is a signature of the same strength in the log. Against: path 2 no longer works without a second machine or host-side token support.
2. **Path 2 authenticates with a token plugged into the host,** which revises plan 23. For: approval at the machine itself. Against: USB token parsing on the host, in the trusted path.
3. **Drop paths 2 and 3 from the first version.** For: one path to get right. Against: no path that survives a compromised client machine.

### 24. Where an export lands, and how anything gets into a cell, are undecided (medium)
**Decided on 2026-12-09: option 1 (decision DX).** Since decision CC a person's development cell is a second named place, which is option 2 beside option 1.
The person "applies it to their own repository" (plan 26), but git is a package (decision AH), package entries "are valid only inside a cell" (BS), and host shells refuse unlisted files (BX): so that repository is not on the host outside a cell, and the approval endpoint "never grants a shell". Nothing says how a repository gets into a cell ("only explicit workspace sharing" against the rejected read-only mount); a copied repository can carry credentials in its git configuration, against "Secrets. Never inside the cell". Nothing says whether the export tool runs git on the agent's repository; if it does, the tool is the confused deputy that the rule about git hooks exists to prevent.
1. **Import and export are typed broker operations between a cell and a named place off the host (a person's machine, or a git host through the proxy). The cell writes the patch series; the trusted tools read patches as text and never open a repository. Import strips git configuration and hooks and is itself reviewed for credentials (recommended).** For: no trusted program parses a repository an agent controlled; the host holds no working copies. Against: all work reaches the host by an import step; the person's machine needs a small client.
2. **A person's repository lives in a cell of their own on the host.** For: git stays inside a cell, as BS requires. Against: a second kind of cell, for people, with its own rules to write.

### 25. The per-cell file view cannot be built from the parts named (medium)
**Decided on 2026-12-09: option 1 (decision DY).**
Plan 26 reuses chroot "as is", but a cell must see a read-only runtime, its workspace and sometimes a third mount. OpenBSD has no bind or null mount (`sys/miscfs/` holds only `deadfs`, `fifofs` and `fuse`), so one chroot cannot contain them. Files "not writable by the cell, even inside the workspace" sit in a directory the cell owns, so ordinary permissions let the cell rename or replace them; and an `unveil` rule binds a directory as it was when the call was made, so a cell with create rights on the parent can move `.git` aside and make a new one (reasoned from `unveil(2)`, not tested).
1. **Protected files are kept outside the workspace and handed to the tools by the launcher (git through `GIT_DIR` and a hooks path outside the tree, shell start-up files from the read-only runtime); no chroot; the cell's view is an `unveil` list set by the launcher over the real paths (recommended).** For: nothing protected is in a directory the cell can write; no new kernel code (finding 17). Against: tools that expect their files inside the tree need per-tool settings; a tool we have not prepared for may write its own.
2. **Path rules on the label, checked at every lookup, including the rename of an ancestor.** For: protects files in place. Against: new kernel code in the lookup path, the code upstream changes most.
3. **One shared chroot for all cells, separated by ownership and label rules.** For: a single runtime tree. Against: every cell sees every other cell's directory names.

### 26. "Other cells and the human's session are unaffected" has no mechanism for several resources (medium)
**Decided on 2026-12-09: option 1 (decision DZ).**
Plan 04's first set caps CPU time, which is a budget and not a share: a cell running at its thread cap can starve the broker and the approval `sshd` until the budget is spent. Disk I/O, kernel memory, proxy connections and the volume of audit events are not in the set (`RLIMIT_RSS` is set and never enforced upstream). The broker denies dispatch on "loss of the audit/budget store", so one cell flooding events can stop approvals for all, including the operation that would destroy that cell. The kill switch has no path that works on a headless machine under load.
1. **Add to decision T: a scheduling floor for host services (the broker, the approval and administration `sshd`, the proxy), so that cells share what is left; a cap for each cell on audit events, proxy connections and disk I/O; and a kill path that needs neither the broker nor the log, reachable from the administration session and the console (recommended).** For: the claim holds for each resource it names; the machine stays controllable under attack. Against: scheduler work in the kernel, beyond what T was costed at.
2. **Narrow the claim to the resources that have a cap, and list the rest as known limits.** For: no new work. Against: a hostile cell can make the machine unapprovable, which is a denial of the control the system exists to give.

### 27. The snapshot store cannot be pruned at securelevel 2, and shared chunks leak between cells (medium)
**Decided on 2026-12-09: option 1 (decision EA).** This revises decision P.
Plan 07: chunks "carry the kernel append-only or immutable flag ... pruning needs a privileged compaction step". With system flags, nothing can remove a chunk on a running system (finding 5); with user flags, the daemon that parses hostile trees can clear them. A cell that rewrites its workspace at every timer tick fills the store; a snapshot is required before each cross-boundary operation, so a full store blocks every approval or drops the rollback point. Chunks are "shared across all workspaces" and store space is charged to cells: if the second cell to store a chunk is not charged, it learns that another cell holds that data.
1. **Chunks are shared within one cell only; each cell's store counts against that cell's quota in full; system flags stay, and pruning happens in early boot under a retention rule; a cell whose store is full is refused further cross-boundary operations until a person frees space, and the others are unaffected (recommended).** For: no channel between cells; one cell cannot fill the store for all. Against: identical data in two cells is stored twice; pruning waits for a reboot.
2. **Shared chunks, with every holder charged in full.** For: saves disk. Against: timing of a write can still reveal that a chunk existed; needs proof that it does not.

### 28. Attaching to a cell's terminal: the filter and the attach tool (low)
**Decided on 2026-12-09: option 1 (decision EB).**
Plan 26 filters a cell's output "the same way" as the diff viewer, with escape sequences inert. Full-screen agent tools then do not work, or the filter becomes an escape-sequence parser in the trusted base; the attach tool is not in plan 26's list of new trusted code. There is no reserved detach key and no indicator, so a cell's output can imitate the host's prompt or a broker prompt in the person's most privileged session.
1. **The attach tool is listed as trusted code; it passes a short fixed set of sequences (cursor movement, colour, clearing) and drops the rest; it draws a status line the cell cannot reach, and one key always detaches (recommended).** For: a person can tell at all times that they are inside a cell. Against: a parser to write and fuzz; some tools will look wrong.
2. **Attach only from a client on the person's own machine, never from a session on the host.** For: no trusted parser on the host. Against: the client becomes the thing to trust.

### 29. The recommended option for "who chooses the regeneration command" does not deliver what it claims (low)
**Decided on 2026-12-09: option 1 (decision EC).** This revises decision BL.
The open choice in plan 26 recommends fixed recipes, "For: the agent chooses neither the command nor unread inputs". A fixed recipe for built output runs the project's own build scripts, which the agent wrote: the command is fixed and its effect is not. "Hashes that the person has read" bind bytes, not origin: if a cell can publish to a public registry (finding 15), the agent publishes its payload, names the hash in the lock file, and the clean cell reproduces it exactly. The option's text in plan 26 now carries this warning; the choice stays open with a changed recommendation:
1. **Generated files do not cross the boundary: only the source change is exported, and the person's own build regenerates the rest (recommended).** For: nothing an agent built is ever trusted. Against: lock files and vendored output must be regenerated outside, by the person.
2. **Fixed recipes limited to tools that execute nothing from the tree** (a formatter, a lock-file resolver with scripts off). For: some generated files can be exported. Against: each recipe must be shown to run no project code.

## 3. Process and release

### 30. One person, a PIN known only to them, and short-lived release keys: nothing says what happens when that person is unavailable (high)
**Decided on 2026-12-09: option 1 (decision ED).**
Decision AL: "if the holder forgets the PIN or is unavailable, that token is dead. Signing then continues only if another person holds the spare with a PIN of their own". Decision AW: there is one maintainer. Release keys are "short-lived", but no plan says what a verifier does when one expires, or who can sign the next. The only stated recovery is enrolling new keys by hand in every machine's firmware, with nobody named to do it. Every erratum and every boot signature stops, and installed systems are not told what to do.
1. **No signed release for others to rely on until a second key holder exists, with a token and a PIN of their own; this is written as a gate beside decision X's ("a dedicated physical machine is required before the first signed release"). Until then builds are marked as test builds (recommended).** For: nobody depends on a chain with a single point of failure; costs nothing now. Against: a first release waits for a second person.
2. **A written succession rule in the key plan (AA): what installed systems do when a release key expires with no successor, and who may enrol new keys.** For: a release can go out with one maintainer. Against: with one person, any rule either names an outsider or ends in "reinstall".
3. **Accept it and say so in the table: updates end with the maintainer.** For: honest. Against: users of a security system need to know its updates can stop without notice.

### 31. Nothing verifies the maintainer's signed merge, and the merge is not pinned to what was reviewed (medium)
**Decided on 2026-12-09: option 1 (decision EE).**
Decision BB produces a signature, "the evidence is in the repository and does not depend on the host", but no builder is said to check it and the host cannot require it (plan 23). The maintainer pushes by the administrator's right, so the host's dismissal of stale approvals does not apply: a push to the branch between the second read and the local merge goes in unread, and the day's wait of decision AZ widens that window. An attacker who holds the maintainer's session at the host can push unsigned commits to main. Plan 23 said a stolen App key "cannot change main" while the same plan says the refusal "is to be confirmed once the settings are on"; that sentence and row AV are corrected to say what is confirmed.
1. **The release build refuses a tree unless the first-parent history of main is an unbroken chain of merges signed by keys on a list kept off the host, pinned in the builder; the maintainer merges a commit hash they read, never a branch name; plan 23 says which ref a release is built from (recommended).** For: the host is no longer trusted for what gets built; the window between review and merge closes. Against: the builder needs the signer list by a path that does not pass through the repository it checks.
2. **Turn on required signed commits at the host.** For: enforced before the build. Against: plan 23 found it blocks agents' unsigned commits; it trusts the host to enforce it.

### 32. Vulnerability handling conflicts with the review rule, the model provider and the public repository (medium)
**Decided on 2026-12-09: option 1 (decision EF).**
- Decision AR wants private reporting to OpenBSD, but "an agent may find a bug, explain it and build the test environment" (plan 24), and the model provider "receives whatever an agent sends" ([threat model](../../THREAT_MODEL.md)): the bug has left before a person has verified it.
- Decision AZ makes every change to the trusted base wait a day and go to a fresh agent, with no exception for an embargoed or urgent fix.
- The only repository is public and the App reaches only it, so an embargoed fix has nowhere private to live.
- "Our own machines may carry it privately" (plan 24) means a release-signed build outside the transparency log, or one inside it that reveals the fix.
- "SLA tiers" has no numbers; where fuzzer crashes are kept is unstated.
1. **Suspected bugs in upstream code are handled by a person, or by an agent running on a model on our own hardware, in a private tree on the maintainer's machine; a written exception to AZ shortens the wait for an embargoed fix and requires the second read afterwards; crash output from fuzzers is kept off the public repository; an embargoed build is signed with a key marked as private and never offered to others (recommended).** For: nothing about an unfixed upstream bug leaves before OpenBSD has it. Against: no local model exists here today and the budget buys none, so for now this means a person alone; slower.
2. **Accept that the provider sees it, and say so in decision AR and in reports to OpenBSD.** For: agents can help. Against: an unfixed bug in OpenBSD is disclosed to a third party before OpenBSD.
3. **No agent touches a suspected upstream bug at all.** For: simplest rule. Against: agents will meet such bugs in the course of other work; the rule needs a way to stop and hand over.

### 33. How long an upstream fix takes to reach a machine is unbounded (medium)
**Decided on 2026-12-09: option 1 (decision EG).** The numbers are decision FM (2026-12-10).
Every upstream fix is public before we can ship it. Upstream's binary patches cannot be reused (decision N), so each erratum is a rebuild on three architectures, two of them emulated ("slow and has not been tried", plan 06), then an offline signing step, then a reboot (finding 5) that stops every cell and, with passphrase disk encryption on a headless machine, needs a person at the console. No plan gives a target time, or says what happens if a release merge is not finished before upstream stops fixing the release we are on.
1. **Plan 24 gets target times by severity, measured from upstream's publication to our signed erratum, and a rule for a late merge (stay on the old base with our own backports, for a stated maximum time); the cost in time of decisions BP, BS and AF is written beside them (recommended).** For: a number that can be missed is a number that can be managed. Against: with one maintainer the targets will be loose, and saying so is the point.
2. **No targets; best effort.** For: no promise to break. Against: users cannot judge their exposure.

### 34. The order of work has steps that depend on later or unplaced work (medium)
**Decided on 2026-12-09: option 1 (decision EH).**
- Step 1 signs "under our keys" on the builder where "No release key is ever used", before step 2 writes the key plan that decision AA requires "before the first signed build".
- Step 5 includes signed relinking (U), which "needs a real TPM driver and bootloader verification"; bootloader verification is step 6, the TPM driver is in no step, and the builder cannot test a TPM. The option chosen in the first audit (C1) had U in the verified-boot step.
- Step 4's Rust components need the toolchain from the package set, which is "not placed".
- Decision BP needs arm64 and riscv64 builders "from the start"; step 1 has the amd64 guest only.
- Decision AC, a tier-1 gate, is not placed.
1. **Correct the order: step 1 uses throwaway test keys and says so; U moves into the verified-boot step, after bootloader verification, with the TPM driver named there; the package toolchains are placed before step 4; the extra builders and AC are placed (recommended).** This is a correction of the list more than a choice; it is left for the maintainer because it changes decision AN.

## 4. Architectures and hardening claims

### 35. riscv64 is named tier 1 but fails plan 17's own gate; arm64 and riscv64 have no TPM driver (medium)
**Settled on 2026-12-08 by decision CG and recorded on 2026-12-09 as decision EI:** tier 1 is amd64 only, which is stricter than option 1.
The gate requires "stack protector+retguard, IOMMU". The base compiler turns retguard on for x86_64, mips64, powerpc and aarch64 only (`gnu/llvm/clang/lib/Driver/ToolChains/Clang.cpp:6935-6942`; there is no `RISCVReturnProtectorLowering` under `gnu/llvm/llvm/lib/Target`). `sys/arch/riscv64/conf/GENERIC` has no IOMMU driver. `tpm` attaches only in the amd64 `GENERIC` (line 83), so decision U's TPM path exists on one architecture. Plan 02 said without qualification that return addresses are protected by retguard; that sentence now names the architectures.
1. **riscv64 is tier 2 until it passes the gate; arm64 stays tier 1 with the pool of decision U until it has a TPM driver, recorded as an exception to D9 (recommended).** For: the gate means what it says; decision BP's work drops from three architectures to two. Against: reverses part of plan 17's scope.
2. **Write retguard for riscv64 as part of decision BP.** For: keeps three architectures. Against: compiler back-end work with no upstream, before anything else is built.
3. **Amend the gate.** For: no work. Against: "security over reach" (plan 17) would be given up at the first test.

### 36. Decision BP contradicts decision J and plan 22, and V is an unrecorded exception to it (medium)
**Decided on 2026-12-09: option 1 (decision EJ).** With tier 1 amd64 only (CG) nothing lags today.
BP: "Each gate, the sanitizer kernel included, runs on three architectures before a protection counts as done" (plan 06). J: "Port KASAN ... for amd64 first ... arm64 follows", and riscv64 never. BO measures kCFI on the amd64 debug kernel. V gives the VM layer to amd64 only; on arm64 the lack is software, so BP's exemption for missing hardware does not cover it. Whether syzkaller can target OpenBSD on anything but amd64 was not checked.
1. **BP applies to protections that ship; debug and test tooling (J, the kCFI measurement) may land on amd64 first, and V is recorded as an exception to BP with a review date (recommended).** For: removes the contradiction without tripling the first debug-kernel port. Against: a bug that only the sanitizer would find on arm64 waits.
2. **Amend J to cover every tier-1 architecture at once.** For: BP as written. Against: the largest port in the plan, tripled, before the first fuzzing run.

### 37. The install, upgrade and recovery kernel is built without the mitigations the plans call non-removable (medium)
**Decided on 2026-12-09: option 1 (decision EK).**
Plan 06: hardening flags are "not removable by Makefile flags for base", and CI asserts mitigations. Upstream's ramdisk kernel removes them: `sys/arch/amd64/conf/RAMDISK_CD:6-7` sets `SMALL_KERNEL` and `NO_PROPOLICE`, and `Makefile.amd64:88-97` then adds `-fno-stack-protector` (which also turns retguard off), `-mno-retpoline -fcf-protection=none`, and a fixed link order. Decision AP keeps the upstream installer. This kernel runs the installer as root on input from the network and is accepted under the release key (plan 14).
1. **Build the install and recovery kernel with the full flags and accept its size; where it must fit a small medium, that medium is dropped (recommended).** For: no release-signed kernel is weaker than the one it installs. Against: a larger ramdisk; some install media no longer fit.
2. **Keep upstream's flags and record the exception under BN with what it exposes.** For: no work. Against: the weakest kernel is the one that runs with the most authority.

### 38. "No IOMMU: DMA devices are tier 2" either leaves tier 1 with no disk or is not applied (medium)
**Decided on 2026-12-09: option 1 (decision EL).**
Plan 16: "no IOMMU -> DMA devices T2 with warning". Every disk controller and network card is DMA-capable. Until `acpidmar` is validated (decision AC), which is every amd64 machine today and every guest including the builder, the rule puts them in opt-in tier 2. Either tier 1 has no disk, or the rule means external ports only, which is the option the first audit (B2) did not choose.
1. **State the rule by port: without a working IOMMU, externally reachable DMA (Thunderbolt, hot-plug PCIe, ExpressCard) is off with no opt-in in tier 1, and internal devices are an exception to D3 recorded under BN with a review date tied to AC (recommended).** For: the rule can be applied; the remaining exposure is written down. Against: internal devices stay trusted for DMA until AC is done.
2. **No amd64 machine is tier 1 until AC is done.** For: D3 holds as written. Against: nothing can be tier 1 for an unknown time; AC's first step is still research.

### 39. Plans 02, 05, 06 and 11 list as decisions things that OpenBSD lacks and no table row covers (low)
**Decided on 2026-12-09: option 1 (decision EM).** Which items are kept was decided on 2026-12-10: FH, FI, FJ and FK.
- Kernel heap quarantine and zero-initialised stack variables (plans 02, 06) are kernel changes outside decision E's exceptions and against BO's "ship what OpenBSD ships". No `-ftrivial-auto-var-init` is set in `share/mk` or the kernel makefiles.
- "No LD_PRELOAD for ... pledged ... processes" (plan 05) cannot be decided by `ld.so`, which runs before a program calls `pledge` (`libexec/ld.so/loader.c:276-284` clears it for set-user-ID programs only).
- Plan 11 requires WPA3/SAE, which OpenBSD does not negotiate (`ifconfig(8)` lists `psk`, `sha256-psk` and `802.1x`), and mentions Bluetooth, for which the tree has no stack.
- New Rust components (decision W) are built by a compiler from ports without OpenBSD's patches; no plan says which mitigations they must carry (the ports compiler was not checked).

The table "overrides older wording in individual plans", so each of these is either void or an unlisted decision.
1. **One table row for each item that is kept, with its cost; the rest are struck from the plans. `LD_PRELOAD` is tied to the cell label and to execpromises, which exist before the loader runs (recommended).** For: every claimed protection has a decision behind it. Against: several of these are real kernel work and may not survive being costed.

### 40. Exceptions to founding rules that are not recorded the way decision BN requires (low)
**Decided on 2026-12-09: option 1 (decision EN).**
BN asks for an entry naming the rule, the reason, the exposure and a review date. Missing:
- D9 (signed and measured boot by default): machines without a TPM have no measured boot; providers that do not allow custom keys "cannot run a verified boot" (plan 14). Plan 21 raises whether tier 1 needs a TPM, for local configuration only.
- D2 (licences in base): LibreSSL carries the advertising clause (`lib/libssl/LICENSE:35, 106`), which is not on the base list; LLVM's exception is only in the licensing note; `libreadline`, `libiberty` and `texinfo` are unchecked.
- D4: decision BH is an entry but names no rule and no review date.
- D5: decisions BN and BU presuppose an unconfined root shell on the host.
1. **Tier 1 requires a TPM and firmware that accepts our keys; anything else is tier 2 and reports itself as such. The licence items become rows under D2. BH gets its rule and date (recommended).** For: D9 holds for everything called tier 1. Against: rented machines without custom keys are tier 2, which excludes many providers.
2. **Tier 1 admits such machines, with an exception entry for each missing protection.** For: reach. Against: "tier 1" then means two different levels of protection.

### 41. Table drift and choices missing from "Open choices" (low, corrected)
Of the choices listed as undecided here, finding 6's and finding 40's were decided on 2026-12-09 (DG, EN); the three GNU components, the target times and where CI runs were decided on 2026-12-10 (FF, FM, EX).
Corrected in the table: row A named rump and veriexec as pieces to port, while I says "rump is not ported" and plan 21 writes its own check with veriexec as reference; row E was not marked as amended; S was called the "first planned kernel change" though step 1 patches the kernel build and step 3 ports KASAN first; AO said "every interface" while six are listed (and the machine record, the TPM policy, the proxy and the interpreter query are not among them); a stray sentence under the open choice in plan 14 referred to "options 1, 3 and 4" of decision U's list. Undecided and now listed as open: whether the release root shares the firmware-link token (finding 6); the licences of the three GNU components (finding 40); whether tier 1 requires a TPM (finding 40); the SLA values (finding 33); where CI runs.

## 5. Scripts

The scripts are the only code in the repository. The review found nothing rated high. Fifteen findings were confirmed by reading the code, most of them after the reviewer had reproduced them against stand-ins; four more came from the third automated review of pull request 1 on the same day, two of them fixed by the session that checked that review. All nineteen are fixed. Most have a test that fails without the fix; three have none (the cleared environment variables and core files in the mint script, the `-I` on the download script's version probe, and the ignore patterns). Two were fixed in part by choice: proxy variables are still honoured by the mint script, because with the certificate store out of the caller's hands a proxy sees the host name only; and the download script's default stays plain text (below).

| Script | What was wrong | Commit |
|---|---|---|
| `mint-agent-token.sh` | A signal during the PIN prompt ended the script and ran the lock before `gpg` had unlocked the token, which then stayed unlocked. | `05242b4` |
| | Finding no card daemon at all counted as "locked". | `05242b4` |
| | A key file only stored in OpenPGP form, or one a passphrase opens, passed as encrypted. | `05242b4` |
| | The host's address could be set through an environment variable, so a leftover from a test could send the request credential to a loopback port. | `05242b4` |
| | A token that `sbx` refused was left alive; a sandbox name could begin with `-`. | `05242b4` |
| | Environment variables could change which certificates `curl` trusts or have it write session keys; core files were not switched off. | `05242b4` |
| | The test passed although revocation sent a wrong credential, and although `curl` read `~/.curlrc`. | `05242b4` |
| | A process search that failed for any reason was read as "no daemon" (third review). Only its "none found" answer counts now. | `82d0e80` |
| `main-protection.jq` | A setting that was absent, null or oddly shaped came out as "off", the weaker value for most of them. | `aa963aa` |
| | Required signed commits were accepted and then left out of the request, which has no field for them. | `aa963aa` |
| | The team name was accepted with a line break at its end. | `aa963aa` |
| | An App named in the bypass list was carried into the new protection (third review). It is now refused; people and teams are still carried. | `4ddcf7c` |
| `fetch-bsd-lists.sh` | One bad reply left gaps for good: an empty overview was kept and trusted by later runs. | `d672d4c` |
| | The server's words reached the terminal through an uncaught exception, past the cleaning. | `d672d4c` |
| | A line or reply without end exhausted memory. | `d672d4c` |
| | Group names `.` and `..` wrote outside the archive's tree. | `d672d4c` |
| | The version probe ran Python without `-I`. | `d672d4c` |
| | The wait was taken from the first duration in a reply, not the longest (third review). | `4122bd8` |
| | An archive did not record its server, so another server's numbering could be mixed in (third review). | `4122bd8` |
| `.gitignore` | No pattern kept a key file out of `git add -A`. | `d672d4c` |

Tests after the fixes: 117 checks for the mint script, 93 for the filter, 64 for the download script; `shellcheck` is clean. Deliberate breakages of each fix were tried and caught.

The search of the tracked files for secrets and personal details found none: no personal name, serial number or key fingerprint; the e-mail addresses are public list addresses and `example.invalid`; the long hexadecimal strings are upstream commit IDs.

Still open in the scripts:
- **`fetch-bsd-lists.sh` connects in plain text by default.** Anyone on the path can read and change what is fetched; `--tls` exists and verifies the server. Options: (1) TLS by default, with a `--plain` switch (recommended; whether the server answers on port 563 has to be tried first); (2) leave the default and keep the warning that the header now carries.
- **The stricter lock check in the mint script has not met a real card daemon.** If the daemon cannot be found by name or through the agent, the mint now stops where it used to go on.
- **None of the three scripts has been run in its changed form against the real host, a real token or the real server.**
