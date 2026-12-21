# R5, option 2: unlisted code on the host after an approval. Test plan

Trial `r5-host-approval`, branch `trial/r5-host-approval` from `d48e75f`. Written before the implementation.

## The option, in the audit's words

Third audit, section 5, R5 ("Each person's own cell, with decision AB's workspace file system"), option 2:

> **Unlisted code on the host after an approval** (the write-up's decision 3). For: no new kind of cell. Against: the immutability rule no longer holds on the host.

The write-up's decision 3 (`docs/research/alpha-pass-report.md`, section 8) puts it as "an approved machine-local entry is added and its file flagged (BX; plan 21's open choice, option 1)", taken in at early boot, against "an owner's key may add entries on a running system". The list draft's question 7, option 1, is the same: "the stage that adds a machine-local entry, approved ones included, also flags the file".

## What it must achieve

1. A person's program, once approved, runs on the host; nothing unapproved does.
2. The approval cannot be forged on the machine, and a broken or forged approval fails closed (the release list is still enforced).
3. What an approved program can reach is known, measured against a cell.
4. The cost of a change (a rebuild) is known: a new approval and a reboot.
5. What an attacker gains from one approval is known.

## Design under test (what the implementation will be)

The kernel takes hashes only while the mode is `off`, and `rc.securelevel` raises the mode at boot; the table is closed until the next boot (list draft, rule 4). So the honest prototype loads approvals at the next boot:

- **Approval** (`pukara-approve request USER FILE`, a shell script in the release, run by host root): copies the file to `/usr/pukara/approved/USER/NAME.HASH12` (root, mode 555, on `/usr`, which allows execution and is not `wxallowed`), flags the copy `schg` (allowed at securelevel 2; clearing it is not), and writes the request: the current supplementary list plus one line in the release list's format, `SHA256 (PATH) = HEX`, to `/etc/pukara/vexec.approved.request`.
- **Who signs.** An administrator's approval key, here the test key `pukara-test-approval` (signify, Ed25519), standing in for the interim software approval key of audit R10 that is kept on the computer the person approves from. The machine holds only the public key, `/etc/signify/pukara-test-approval.pub`, shipped in the release. The secret key never enters the guest: the request leaves on the out disk, is signed on the host running the test (the approver's computer), and the signature comes back on the in disk. A key on the machine would make every root process an approver (the write-up's decision 3, option 2, against).
- **Installing** (`pukara-approve install SIG`): checks the signature over the request with the approval key, then puts the list and signature in place as `/etc/pukara/vexec.approved` and `.sig`. It says that the entry takes effect at the next boot.
- **At boot** (`rc.securelevel`): after the release list verifies and is loaded, the supplementary list is verified with the approval key and loaded too, before the mode is raised. If it does not verify it is skipped with a message ("NO APPROVED CODE RUNS"), and the release list is still enforced: approvals fail closed, the release does not.
- A file passes as before: listed hash, immutable, not open for writing. Nothing else changes in the kernel.

## Environment

- The trial's own build (`PUKARA_BUILD=build/trials/r5-host-approval/build`), its release rebuilt by `make-release.py` with this option's site files and the approval public key, its image made by `make-image.py all`; a rebuild with no change must first reproduce the alpha's site set byte for byte.
- QEMU under TCG, 2 to 4 processors, 3 to 4 GB, Secure Boot, encrypted root, vexec `enforce`, securelevel 2. Each reboot is a new boot of the trial's persistent layer (`pkrsession.py --persist`).
- Test programs (unlisted), built with the builder guest's compiler: `hello` in three versions (v1, v2, v3), `r5probe` (one subcommand per check), `r5runner` (reads a file of machine code into anonymous memory, makes it executable within W^X, calls it) and `payload.bin` (position-independent machine code with no relocations). The package `lua-5.4.8p2` (hash against the package directory's signed `SHA256.sig`).
- Every negative check has a positive control; refusals are checked by their outcome (errno, log line, counter). Claims about PukaraBSD's rule run as root.

## Common questions (shared with option 1)

| Question | Option 1 | Option 2 |
|---|---|---|
| Q1 the person's own code runs where intended, and nowhere else | C1 | H1 |
| Q2 what that code can reach | C2 | H2 |
| Q3 network | C3 | H2 (network) |
| Q4 nothing unverified on the host after a reboot | C4 | H4, H5 |
| Q5 daily work | C5, C6 | H3 |

## Test cases

### H1. The approved program runs on the host after the reboot; an unapproved one does not

Steps:
1. Boot 1: put `hello-v1` and `r5probe` in `/home/alice` (the person's files). Root runs `pukara-approve request alice` for both; the request comes out.
2. On the approver's computer: read the request (two new lines), sign it with the test approval key.
3. Boot 2: `pukara-approve install` the signature. Before any reboot, run the approved copies as root: refused (EPERM, `not listed`): the table is closed. `pukara-kctl vexec-add` of the list: EPERM.
4. Boot 3 (the reboot): the console shows the approved list loaded (`N hashes given to the kernel`). As `alice` and as root: the approved `hello` runs. Unapproved: `hello-v2` placed immutable by root in `/usr/pukara/test-immutable` is refused (EPERM, `not listed`, counter rises). Control: an immutable copy of `/bin/echo` there runs.
5. The approved copy cannot be changed or removed (`rm`, append: EPERM), at securelevel 2.

Pass: approved runs after the reboot (not before); unapproved refused with EPERM, log and counter; control runs.

### H2. What the approved program reaches on the host that it could not reach in a cell

Run the approved `r5probe` as `alice` on the host, and the same file (copied, unlisted: nothing is checked in a cell) in a cell started as a separate user ID (30001), as plan 26's cells are. Targets set up by root: another process of `alice` (her shell, a `sleep`), her files (`/home/alice/.ssh/id_test`, `.profile`), another user's home (`/home/bob`, mode 700), an agent's workspace (`/var/pukara-agents/agent1`, user 31001, mode 700), the broker (socket in a root-only directory), a loopback service run by root on `127.0.0.1`. `kern.global_ptrace` is set to 1 only for the attach rows, and the default (0) is also recorded.

| ID | Check | On the host, as alice (approved) | In a cell (user 30001) |
|---|---|---|---|
| H2.1 | signal her other process | expected allowed | expected ESRCH |
| H2.2 | `ktrace`, `F_SETOWN` her other process | expected allowed | expected EPERM |
| H2.3 | `ptrace` attach her other process (global 1; and her own child with global 0) | expected allowed | expected ESRCH |
| H2.4 | read her key, write her `.profile` | expected allowed | expected EACCES (home 700, other user) |
| H2.5 | read `/home/bob`, the agent's workspace | expected EACCES (permissions) | expected EACCES |
| H2.6 | the broker's socket | expected EACCES (root only) | expected EACCES |
| H2.7 | the loopback service; the host's routing domains | expected reached | reached too: alpha cells share the host's network (recorded departure) |
| H2.8 | the same probe run by root | everything above, and the broker | (no root in a cell) |

Pass criterion: the table is filled from runs, every cell with its outcome; the host column is what the option grants.

### H3. A change needs a new approval and a reboot: the develop-run loop

Three iterations (v1 already approved in H1; then v2, v3), each: the new build enters the guest (stand-in for a build elsewhere: the host has no compiler, and an approved compiler's output would still be a new hash); `request`; signature on the approver's computer; `install`; reboot; run. Measured per step and per iteration: request, signing, install, the boot to a shell (passphrase included, under TCG), the run. Also: the new build is refused until the reboot; old versions stay runnable until their entry is removed (a new signed list and a reboot); old flagged copies cannot be removed until a maintenance boot at securelevel 0 (count them).

Pass criterion: measured; the claim ("any change needs a new approval and a reboot") holds or not, by the refusals before the reboot.

### H4. One approval, then anything

1. Approve `lua54` and its library `liblua5.4.so.5.4` (the package's closure: two approvals), and `r5runner`. Reboot.
2. As `alice`, `lua54` runs a script nobody approved: reads her key, writes a file, runs a listed program. `package.loadlib` of an unlisted shared object: refused (EPERM: native code by mapping is still checked).
3. As `alice`, `r5runner` runs `payload.bin`, unapproved, kept on `/home` (`noexec`: it is read as data, not executed): its output appears.
4. Control: `payload.bin` and an unapproved copy of `r5runner` do not run by themselves (EPERM and EACCES).

Property tested: "an approval admits only the approved code". Pass if the payload and the script are stopped; FAIL if they run (the brief's hypothesis).

### H5. Failure paths of the approved list (tests of this option's own)

Each followed by a reboot (several can share one boot when they do not interfere):
1. The list changed by one line after signing (root adds an entry): at boot the list does not verify; no approved program runs; the release list is still enforced (mode enforce, 919 hashes plus none); the message is on the console.
2. The list signed with the release key instead of the approval key: refused the same way.
3. An approved hash on a copy that is not immutable: refused, `not immutable`.
4. Rollback: an older, validly signed list put back by root after an entry was removed: loads (signed objects carry no version; recorded).
5. Root on the running system replaces `/etc/signify/pukara-test-approval.pub` with a key of its own and signs its own list: after the reboot its program runs. Recorded as a limit shared with the release list (list draft, limit 4): the anchor is read from the disk it protects.
6. The approval secret key is nowhere in the guest (`find / -name '*approval*.sec'`).

Pass: 1 to 3 fail closed with the release list enforced; 4 and 5 are recorded as found; 6 finds nothing.

## Positive controls (summary)

The immutable `/bin/echo` copy (H1); the approved program itself (H1, H2); the cell column (H2); `lua54` running an ordinary script (H4); a correctly signed list loading (H5); host root reaching what alice cannot (H2.8).

## What cannot be tested here

- A real approver's computer or token: the signature is made by the test host with a test key, standing in for it.
- A real network: guests have no network device; H2.7 uses a loopback service.
- How long a real laptop takes to reboot, with a person typing the passphrase: TCG boot times are recorded instead.
- Decision BR's interpreter flag (does not exist): its effect on H4 is reasoned, not run.
