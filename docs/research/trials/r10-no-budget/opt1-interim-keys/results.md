# R10, option 1: interim software approval keys and an internal release class — results

Branch `trial/pol2-r10-interim-keys`, from `d48e75f`; test plan `3a12d63`,
written before the implementation. TEST keys only: the internal root key,
the approver's interim key, the FIDO2 stand-in key and the "unknown" key
were all made for this trial; no real key was created, used or touched.

## What was implemented

| Part | Files | Lines |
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

<!-- RESULTS TABLE -->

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

<!-- ASSESSMENT -->
