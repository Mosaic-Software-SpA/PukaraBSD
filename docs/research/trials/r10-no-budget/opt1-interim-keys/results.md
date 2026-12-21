# R10, option 1: interim software approval keys and an internal release class — results

Branch `trial/pol2-r10-interim-keys`, from `d48e75f`; test plan `3a12d63`,
written before the implementation. TEST keys only: the internal root key,
the approver's interim key, the FIDO2 stand-in key and the "unknown" key
were all made for this trial; no real key was created, used or touched.

## What was implemented

| Part | Files | Lines (added plus removed) |
|---|---|---|
| Approval verifier and request maker (POSIX sh and awk, base `ssh-keygen` only) | `prototype/approval/pukara-approval-verify`, `pukara-approval-request` | 341, 70 |
| Exception records (BN-R10-1, BN-R10-2, end 2027-06-30) | `prototype/approval/exceptions` | 5 |
| FIDO2 stand-in (host only, tests only) | `prototype/approval/sk-standin.py` | 88 |
| Internal root key, encrypted at rest with `age` (passphrase, scrypt) | `scripts/alpha/make-internal-key.sh`, `typepass.py` (test helper) | 56, 57 |
| Release class in both signed lists; signing through `age -d \| signify -S -s -` | `scripts/alpha/make-release.py` | +93 |
| Installer: only the internal key, and the class header required after the signature check | `scripts/alpha/make-ramdisk.sh`, `jobs/ramdisk.sh` | +11, +33 |
| Verification-list check at boot | `site/usr/pukara/libexec/check-signed-list.sh`, `site/etc/rc.securelevel` | 85, +20 |
| Medium, refusal tests, boot test | `make-image.py`, `jobs/image-medium.sh`, `make-class-variants.sh`, `boot-test.py` | +108, +37, 100, +6 |

In all 15 files, +1081 and -29 lines (`git diff --stat d48e75f`, without
`docs/`). Commits: `190a398`, `34de5df`, `1e21ec4`, `166236c` and the
results commit.

### The design as built

- **Approval (a).** A request is canonical text: format, machine (the
  SHA-256 fingerprint of the host's Ed25519 key), operation, its
  arguments, a 128-bit nonce, an expiry. The approver signs it with
  `ssh-keygen -Y sign -n pukara-approval-v1`. The verifier checks, in
  order: the signers file's rules (only `approver` lines, the namespace,
  a software key only with `valid-before` no later than the BN record's
  end date), the request's form, the machine, the expiry (at most 24 h
  ahead), the signature (base `ssh-keygen -Y verify`), the signature's
  own bytes (key type, namespace, and for an `sk-` key the flags user
  presence 0x01 and user verification 0x04), then the nonce, claimed by
  an exclusive create. One log line per acceptance names the request's
  and signature's hashes, the key, the class (`interim-software` or
  `fido2`) and the record.
- **Internal release class (b).** The internal root key is a signify key
  made in `/dev/shm` and kept only as an `age` file (passphrase). This is
  the trial's stand-in for plan 23's arrangement: **the maintainer would
  keep it as plan 23 keeps the App key, encrypted to the OpenPGP key on
  the existing token, with nothing on that token changed.** Both signed
  lists begin with one signed line,
  `# PukaraBSD signed list: purpose=P class=internal key=pukara-internal-root alg=ed25519 release=R`.
  The ramdisk trusts only that key and requires the line after the
  signature check; `rc.securelevel` loads the verification list only
  through `check-signed-list.sh`, which requires `purpose=vexec-list`.

## Results

Paths are relative to the trial directory `build/trials/pol2-r10-interim-keys/`.
Run stamps: image build and installer runs 2026-12-03 05:4x-06:10 UTC
(`notes/image-run.log`); sessions as named in their logs.

### Release class: key, installer, boot (b)

| ID | Result | What the run printed | Evidence |
|---|---|---|---|
| B0.1 | PASS | only `pukara-internal-root.pub` and `.sec.age` (header `age-encryption.org/v1`, one `scrypt` stanza) | `notes/b0.log` |
| B0.2 | PASS | no clear copy of the internal key under the trial or in `/dev/shm` (key-number search; control: the alpha's TEST pair matches itself) | `notes/b0.log` |
| B0.3 | PASS | wrong passphrase: "age: error: incorrect passphrase", no signature file | `notes/b0.log` |
| B1 (install) | PASS | "Signature Verified", every set "Verifying ... 100%", all sets installed, the installer exited 0 | `build/logs/pukara-install.console.log`, `notes/image-run.log` |
| B1 (first boot) | PASS | `pukara: verified: /etc/pukara/vexec.manifest: purpose=vexec-list class=internal key=pukara-internal-root release=0.0-alpha, 922 lines`; `922 hashes given to the kernel`; `mode=enforce hashes=801` (distinct hashes); securelevel 2 in A0 | `build/logs/pukara-firstboot.console.log` |
| control | PASS | check-tamper: one byte of `site80.tgz` changed, "Checksum test for site80.tgz failed", exit 1, nothing installed | `build/logs/pukara-tamper.console.log` |
| B2a | PASS | OpenBSD's own `SHA256.sig`: "Signature check of SHA256.sig failed. PukaraBSD installs no unverified set.", exit 1, `/mnt` empty | `build/logs/pukara-class-b2a.console.log` |
| B2b | PASS | unknown TEST key: the same refusal, exit 1, nothing installed | `build/logs/pukara-class-b2b.console.log` |
| B2c | PASS | internal key, `class=production`: "SHA256.sig is not a release of class internal. PukaraBSD installs no unverified set.", exit 1, nothing installed | `build/logs/pukara-class-b2c.console.log` |
| B2d | PASS | internal key, no header (the alpha's format): the same class refusal, exit 1, nothing installed | `build/logs/pukara-class-b2d.console.log` |

### Approvals on the image (a), run 2026-12-06

**The FIDO2 key in A4 is a software stand-in** (`prototype/approval/sk-standin.py`). These tests show the
verifier's logic: what it does with the signature's flags and the end dates. They do not show a token's
protection of its key, its PIN or its touch. That part stays BLOCKED (decision AY: nothing bought).

**A fault in the option, found and fixed first.** The first session (2026-12-03, `notes/session1.log`,
32 FAILs) refused every request as malformed. Cause (`notes/diag.log`: `last: [010]`): OpenBSD's
`od -tu1` prints the byte 10 as `010`, so the check "the last byte is LF" (`= 10`) failed on the image.
The host dry runs had passed, because Debian's `od` prints `10`. Fix: `tail -c 1 | tr -d '\n' | wc -c` must
be 0. The request maker now calls the verifier through `sh`. **The image still carries the old copy**:
the sessions ran the fixed scripts from the session input (`$PKR_IN/fixed/`, through `sh`), with the image's
`/usr/bin/ssh-keygen`, signers file, exceptions and state directory. No image rebuild.

Sessions: `notes/runs/r10-s1b.log` (A0 to A3, B2e, B3), `notes/runs/r10-s2b.log` (A1b, A4, signed on the
host by `tests/a4-host.sh`, `notes/a4-host.log`), `notes/runs/r10-s3.log` (root replaces the key).
Securelevel 2, vexec enforce, uid 0 in each (A0).

| ID | Result | What the run printed | Evidence |
|---|---|---|---|
| A0 | PASS | securelevel 2, enforce, uid 0, ssh-keygen listed and schg | `notes/runs/r10-s1b.log:6` |
| A1 (positive control) | PASS | `accepted`, class `interim-software`, record BN-R10-1; nonce file; one log line | `notes/runs/r10-s1b.log:17-20` |
| A1b | PASS | signed by the host's OpenSSH 10.0: accepted | `notes/runs/r10-s2b.log:6` |
| A2a (key not enrolled) | PASS | `refused bad-signature`, no Good line, no nonce file | `notes/runs/r10-s1b.log:23-25` |
| A2b (changed after signing: arg, expiry, operation) | PASS | each `refused bad-signature`, no nonce file | `notes/runs/r10-s1b.log:28-35` |
| A2c (expired) | PASS | `refused expired` | `notes/runs/r10-s1b.log:38` |
| A2d (replay; reused nonce) | PASS | `refused replay` both; still one log line | `notes/runs/r10-s1b.log:42-45` |
| A2e (other machine) | PASS | `refused other-machine` | `notes/runs/r10-s1b.log:48` |
| A2f (other namespace) | PASS | `file`, `pukara-approval`: `refused bad-signature` | `notes/runs/r10-s1b.log:51-53` |
| A2g (key past its end date) | PASS | `refused bad-signature` | `notes/runs/r10-s1b.log:56` |
| A2h (six malformed forms) | PASS | each `refused malformed` | `notes/runs/r10-s1b.log:61-71` |
| A2i (bad signers files) | PASS | no `valid-before`, too late, RSA: `refused signers-file`; control accepted | `notes/runs/r10-s1b.log:74-80` |
| A3a (copied key file) | PASS (weakness shown) | the copy approves: holding the file is approval | `notes/runs/r10-s1b.log:83` |
| A3b (file modes) | PASS (measured) | other user: Permission denied; root reads and signs; 0644 refused by ssh-keygen | `notes/runs/r10-s1b.log:86-98` |
| A3c (passphrase) | PASS (measured) | no passphrase: no signature; with it: accepted; 20 guesses in 8 s (`-a 16`), 27 s (`-a 64`) | `notes/runs/r10-s1b.log:101-117` |
| A3d.plain | FAIL (test fault) | "Error connecting to agent": the script did not reach the agent; the option is not involved | `notes/runs/r10-s1b.log:123` |
| A3d (confirm) | PASS (measured) | `-c` with no: no signature; yes: accepted | `notes/runs/r10-s1b.log:126-127` |
| A3d.ttl | NOT SHOWN (test fault) | The script printed PASS, but the agent was not reachable at that step ("Error connecting to agent", "No private key found"), and the check passes whenever no signature file exists (`tests/session1.sh:248-250`, with no control that signs within the 5 s). A key added with `-t 5` was not tested. | `notes/runs/r10-s1b.log:128-130` |
| A4a (stand-in, UP+UV) | PASS | ssh-keygen Good; verifier `accepted`, class `fido2` | `notes/runs/r10-s2b.log:11-14` |
| A4b (UP only) | PASS | ssh-keygen **Good**; verifier `refused no-user-verification` | `notes/runs/r10-s2b.log:17-19` |
| A4c (no flags; UV only) | PASS | ssh-keygen Good; verifier `refused no-user-presence` | `notes/runs/r10-s2b.log:22-29` |
| A4d (after the end date) | PASS | software key refused ("key has expired"); sk key accepted; also with the record ended | `notes/runs/r10-s2b.log:33-43` |
| A4e (flags agree) | PASS | the verifier's flags equal ssh-keygen's for 0x05, 0x01, 0x00, 0x04 | `notes/runs/r10-s2b.log:15,20,25,30` |
| B2e | PASS | only the installed list verifies; e2 to e6 each refused with its reason | `notes/runs/r10-s1b.log:135-145` |
| B3 | PASS | signers end date = record end date 20270630; the login message names both records | `notes/runs/r10-s1b.log:182-183` |
| B2f | NOT RUN | | |

### Root replaces the approval key (R5's question), run 2026-12-06

| ID | Result | What the run printed | Evidence |
|---|---|---|---|
| R.flags | measured | `/etc/pukara/approval-signers` is `-rw-r--r-- root`, flags `-` (no schg); `/etc/pukara/exceptions` the same; the verifier is schg | `notes/runs/r10-s3.log:5-7` |
| R.list | measured | the signers file is not on the verification list (0 lines): only executables are listed and made schg | `notes/runs/r10-s3.log:10` |
| R.control | PASS | root's own new key, before the change: `refused bad-signature` | `notes/runs/r10-s3.log:13` |
| R.attack | **FAIL (attack works)** | root appends its key line (end date copied from the file) and approves its own request: `accepted ... class=interim-software record=BN-R10-1` | `notes/runs/r10-s3.log:15-16` |
| R.replace, R.replay | NOT RUN (test fault) | my replacement line broke the file's rules, so both were refused `signers-file`, which says nothing about the attack | `notes/runs/r10-s3.log:19,22` |

**What the design says.** The signers file is a plain file in `/etc/pukara/`, written by the release
(`make-release.py --approval-signers`), not flagged, not signed, not on the verification list. The plan
(`test-plan.md`, design under test) says nothing about protecting it. So, at securelevel 2 under enforce,
root on the machine can enrol its own key and approve its own operations; it could also edit the exceptions
file to move the end date, and delete nonce files. In the design the check belongs in the broker, behind the
separate channel of decision Q, which is not built; until then the approval protects nothing against root on
the machine. A small change closes the plain-file part: list the signers file and the exceptions file on the
verification list (or give them schg in `install.site`), so changing them needs a reboot to securelevel 0.
Not built or tested here.


## Deviations from the plan

1. **`signify -C` refuses a list of a class.** It rejects any line that is
   not a checksum ("unable to parse checksum line # PukaraBSD signed
   list: ..."), so a release of a class cannot be checked by hand the way
   OpenBSD documents (`signify -C -p KEY -x SHA256.sig`). The installer is
   not affected (it looks for each set's line with `fgrep -qx`), and the
   medium job now checks the way the installer does (`signify -V`, then
   one line per set). A design that keeps `signify -C` working: list a
   small file, say `RELEASE-CLASS`, in `SHA256` like any set, and have the
   installer require its known hash. Not built here.
2. **The internal key exists in clear for a moment.** `signify -G` cannot
   write a secret key to standard output, so `make-internal-key.sh` makes
   the pair in `/dev/shm` (tmpfs, checked), encrypts the secret half with
   `age` and removes it. B0 found no clear copy afterwards. Signing never
   writes it: each signature is `age -d FILE | signify -S -s -`.
3. **The verifier's behaviour after the BN end date changed before the
   runs.** As first written, it refused the whole signers file once the
   record had ended, FIDO2 lines included. Software lines can never
   outlive the record (their `valid-before` may not be later than its end
   date), so it now keeps the end date as the bound, and a software
   signature after the end is refused twice: by `ssh-keygen` (the key has
   expired) and by the class check (`record-ended`, which the lint makes
   unreachable in practice). A4d tests both cases.
4. **B2a-d run from one medium.** The four set directories sit beside
   `8.0/amd64` on the medium as hard links to the same sets (no space
   used), each with the `SHA256.sig` it is to be refused for. A new
   `make-image.py check-class` runs the installer on each.
5. **A1b and A4's requests were made on the host**, naming the image's host
   key fingerprint from session 1, with the same request maker
   (`pukara-approval-request -m`), and checked on the image in session 2.
6. **A3c "with the passphrase"** signs with a copy decrypted by
   `ssh-keygen -p -P PASS -N ''`, because the session has no terminal to
   type into; the passphrase's effect is the same. **A3d's prompt text**
   comes from the source (`usr.bin/ssh/ssh-agent.c`, `confirm_key()`: "Allow
   use of key %s? Key fingerprint %s"), not from a screen: the agent sends
   it to the askpass program, which shows nothing in a session.
7. **A4 without hardware.** `sk-standin.py` writes exactly the bytes a
   token and `ssh-keygen` produce (`PROTOCOL.u2f`), with whatever flags
   the test asks for. It shows what the verifier does with the flags; it
   cannot show a token refusing to sign without a touch or a PIN.
8. **Harness.** `make-ramdisk.sh` first failed with "bsd.rd is not
   verified": mktrial links the upstream files into the trial, `signify`
   opens files with `O_NOFOLLOW`, so the check of the linked
   `8.0-amd64-SHA256.sig` fails, and `fetch-release.sh` then deletes the
   link. Copying the two `.sig` files into the trial's `build/upstream`
   fixed it. The shared files were not changed.

## Measured costs

- **Once:** make the internal root key (`make-internal-key.sh`: one
  passphrase, typed twice) and the ramdisk that trusts it
  (`make-ramdisk.sh`, 75 s in the builder guest). Enrol each approver: one
  line in `/etc/pukara/approval-signers`, with the BN end date as
  `valid-before`.
- **Each release:** `make-release.py --class internal ...` asks for the
  passphrase twice (the verification list and `SHA256`); nothing else
  changes in the release steps. `make-image.py`: the medium job took 305 s
  here, as in the alpha.
- **Each approval:** the machine prints the request; the approver reads it
  and signs it with one `ssh-keygen -Y sign` command on their own
  computer; the signature goes back to the machine. No second computer or
  token. The verifier runs base tools only.
- **The end of the departure:** the FIDO2 upgrade needs no code change. An
  `sk-ssh-ed25519@openssh.com` line goes into the signers file and the
  software lines come out (A4); the release key moves to a token, and a new
  ramdisk and release are made under the production class.
- **Code:** +1081 lines over 15 files, of which 584 are new prototype
  scripts (verifier 341, request maker 70, stand-in 88, list check 85).
- **Reboots:** none beyond the alpha's.
<!-- COSTS-A3 -->

## Assessment by the rubric

- **Security.** Every approval attack from outside held on the image, each with its positive control
  (A1, A1b, A4a). A4 shows the verifier refusing what `ssh-keygen -Y verify` accepts (UP only, no flags),
  with a software stand-in, not a token. Root on the machine approved its own request by adding a key to
  the unprotected signers file (R.attack). The interim key is a plain file: whoever copies it approves (A3a).
- **Soundness.** Works as designed after one portability fault (OpenBSD `od`), which the host dry runs missed.
  The image still carries the faulty copy.
- **Fitness.** One `ssh-keygen -Y sign` per approval; the FIDO2 upgrade is an enrolment change (A4d).
  See `assessment.md`.
