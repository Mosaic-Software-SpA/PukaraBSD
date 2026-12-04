# R10, option 1: interim software approval keys and an internal release class

Test plan, written before the implementation, on branch `trial/pol2-r10-interim-keys` (from `d48e75f`). Trial track `pol2`. Test keys only: no real key is made, read or touched, and the maintainer's own token is not involved in any way.

## The option, in the audit's words
Third audit, section 5:
> **R10. Working within decision AY.**
> 1. **Interim software approval keys and an internal release class, each recorded under BN with an end date (recommended).** For: staff machines can be used before tokens are bought. Against: weaker keys for a while.
> 2. **Nothing on staff machines until tokens can be bought.** Against: no use until then.

Section 3, items 4 and 5:
> 4. **No signed release can reach staff machines while no money is spent** (AK, AY; findings 6, 30). *Recommended:* an internal release class, built on a machine the business already has. Its root key is kept the way plan 23 keeps the App key, until a token can be bought.
> 5. **Approvals need two FIDO2 tokens per person, and a second computer** (AJ, Q, AY; finding 23). *Recommended:* interim software approval keys on the computer the person approves from, recorded as a departure under BN.

Section 7.3:
> It proves the approval keys with a challenge signed by `ssh-keygen -Y sign`. The broker's own verifier checks the challenge, because `-Y verify` ignores the PIN and touch flags.

## What it must achieve
1. **Approvals.** A signature made with an ordinary Ed25519 key on the approver's own computer approves exactly one request: the operation, its arguments, a nonce, an expiry and the machine it names. It is accepted once, before its expiry, on that machine only, under the approval namespace only, and only from an enrolled key. It is checked on the PukaraBSD image under `enforce` at securelevel 2, with `ssh-keygen` from base.
2. **The interim keys end by themselves.** Each software key is enrolled with the end date of its BN record, and the verifier refuses it after that date without anyone acting. A software key enrolled with no end date is refused.
3. **The upgrade to FIDO2 is a change of enrolment.** When `sk-ssh-ed25519` keys arrive, they are added to the signers file and the software lines are removed or simply run out. The verifier refuses an `sk-` signature that lacks user presence or user verification, which `ssh-keygen -Y verify` does not do for a plain key.
4. **Releases.** A release signed with an "internal root" key, kept encrypted at rest, is accepted by the installer and by the verification-list check at boot. Both refuse a release signed with OpenBSD's key, one signed with an unknown key, and one signed with the internal key but marked for another class.
5. **Visibility (BN).** Both departures have a record with purpose, end date and replacement plan, and a person sees it on the machine.

Rubric (README): security (the invariants hold under the attack tests, failures fail closed), soundness (the mechanism works as designed, including failure paths), fitness (daily use, one maintainer's upkeep).

## Design under test (to be implemented on this branch)
- `prototype/approval/`: `pukara-approval-request` (makes a canonical request), `pukara-approval-verify` (the verifier), both POSIX `sh` and `awk`, so that they run on the image with base tools only (the image has no Python and no compiler); `sk-standin.py` (host only, a software stand-in for a FIDO2 token, for test A4); the on-image test script.
- The canonical request (one `key: value` line each, this order, LF, printable ASCII): `format: pukara-approval-request-v1`, `machine:` (the SHA-256 fingerprint of the machine's Ed25519 host key), `operation:` (one of decision BF's ten), `arg:` (0 to 8, the broker's argument grammar), `nonce:` (32 lower-case hex digits from `/dev/urandom`), `expires:` (Unix time). Signed with `ssh-keygen -Y sign -n pukara-approval-v1` (the broker protocol's fixed namespace; the brief writes "pukara-approval"). In the broker this is the approval text with a `machine:` line added (second audit, finding 18); the trial keeps the verifier separate so that it can run on the image as it is.
- The signers file is `ssh-keygen`'s allowed-signers format. Every line: principal `approver`, `namespaces="pukara-approval-v1"`. A software key (`ssh-ed25519`) line must carry `valid-before="YYYYMMDDZ"` no later than the BN end date that the machine's record states; `ssh-keygen` itself then refuses the key after that date, and the verifier checks it again. `sk-ssh-ed25519@openssh.com` lines need no end date. Any other key type is refused.
- Order of the verifier's checks: signers file rules; strict parse; machine; expiry; `ssh-keygen -Y verify -O print-pubkey`; for an `sk-` key, the flags read from the signature blob (user presence 0x01 and user verification 0x04 both required); the nonce claimed by an exclusive create (`set -C`), so a replay is refused; a log line (time, nonce, request and signature hashes, key fingerprint, key class, BN record).
- The internal root key: a signify Ed25519 test key made in memory-backed storage (`/dev/shm`), encrypted at rest with `age` and a test passphrase, the clear copy removed. Each signature decrypts it into a pipe straight into `signify -S -s -`. **The maintainer would keep the real key with their existing arrangement of plan 23 (a file encrypted to the OpenPGP key on the token they already have); `age` stands in for it here only because the trial has no hardware. Nothing on the existing token changes, in this trial or in that arrangement.**
- The class: both signed lists (`SHA256` and the verification list) gain one signed first line, `# PukaraBSD signed list: purpose=P class=internal key=pukara-internal-root alg=ed25519 release=R`. The installer (`install.sub` in the ramdisk, via `jobs/ramdisk.sh`) trusts only `pukara-internal-root.pub` and requires that line with `purpose=release-sets class=internal`; `rc.securelevel` requires it with `purpose=vexec-list`, strips it, and hands the rest to `pukara-kctl` as before.

## Environment
- Host (signing side, and the approver's computer for A1b and A4): Debian 13 on x86-64, no hardware virtualization; `signify-openbsd` 32; OpenSSH 10.0p2; `age` 1.2.1; Python 3 with `cryptography` 43 (stand-in only).
- Guest: the trial's image built from this branch (OpenBSD 8.0 with the prototype kernel, encrypted root, Secure Boot test keys), multi-user boot, vexec `enforce`, securelevel 2; `/usr/bin/ssh-keygen`, `ssh-agent`, `ssh-add`, `signify`, `openssl` (LibreSSL), `od` and `awk` from base. Runs through `vmslot` and `pkrsession.py`. Every on-image test first records `kern.securelevel`, the vexec mode and count, `id -u` (root), and that `/usr/bin/ssh-keygen` is listed and `schg`.

## Tests
Every result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. A refusal is checked by its outcome: the verifier's refusal code, `ssh-keygen`'s own message, and that no nonce file was created, not the exit status alone.

### (a) Software approval keys
| ID | Steps | Expected | Pass if |
|---|---|---|---|
| A0 | Record the environment above on the image | securelevel 2, mode enforce (2), count > 0, uid 0, ssh-keygen listed and schg | all five hold |
| A1 | Make a request on the image (`egress-allow example.org 443`); sign it with an enrolled interim Ed25519 key (`ssh-keygen -Y sign -n pukara-approval-v1`); verify | `accepted`, class `interim-software`, the key's fingerprint, BN record id; nonce file created; one log line | all of these (positive control for A2) |
| A1b | As A1, but signed on the host with Debian's OpenSSH 10.0 (the approver's computer is not PukaraBSD) | accepted | as A1 |
| A2a | Sign with a key that is not enrolled | `refused bad-signature`; ssh-keygen prints no "Good" line | refusal code, no nonce file |
| A2b | Change one byte of a signed request: an argument, the expiry, the operation | `refused bad-signature` (expiry raised: also signature) | each refused; no nonce file |
| A2c | A request signed correctly with `expires` in the past | `refused expired` | code, no nonce file |
| A2d | Submit A1's request and signature again; then a new correctly signed request that reuses A1's nonce | `refused replay` both times | code; the log has one line for that nonce |
| A2e | A request signed correctly that names another machine's fingerprint | `refused other-machine` | code |
| A2f | The same request signed under another namespace (`file`, and `pukara-approval` without `-v1`) | `refused bad-signature` | code; ssh-keygen's namespace error |
| A2g | The interim key enrolled with an end date already past | `refused bad-signature` (ssh-keygen: key has expired) | code and ssh-keygen's message; positive control A1 |
| A2h | Malformed requests: an unknown key line, a CR, a tab, a missing field, two `nonce:` lines, a 31-digit nonce | `refused malformed` | each |
| A2i | A signers file with a software key line without `valid-before`, or with one later than the BN end date, or an RSA key | `refused signers-file` before any signature is looked at | each |
| A3a | Copy the enrolled key file (no passphrase) to another directory; sign a fresh request with the copy | accepted: possession of the file is approval | the weakness is shown, recorded |
| A3b | File modes: the key at 0600 owned by an ordinary user; read it as another ordinary user, and as root; sign as root with it; set 0644 and sign as its owner | other user: EACCES; root: reads and signs; 0644: ssh-keygen refuses its own key ("UNPROTECTED PRIVATE KEY FILE") | measured, each outcome recorded |
| A3c | Passphrase: key encrypted with `-a 16` (default) and `-a 64`; sign without the passphrase; with it; time 20 wrong guesses (`ssh-keygen -y -P guess`) | no passphrase: refused; with: accepted; seconds per guess measured | measured |
| A3d | ssh-agent: key added without `-c`: sign through the agent with no prompt; added with `-c` and `SSH_ASKPASS=/usr/bin/false` (the person says no): refused; with `/usr/bin/true` (yes): signed; added with `-t 5`: refused after 6 s | as stated; the confirmation prompt names the key, not the request | measured, each outcome recorded |
| A4a | `sk-ssh-ed25519` signature from the host's software stand-in, flags UP and UV, over a request for the image; the key enrolled without an end date | ssh-keygen: Good; verifier: `accepted`, class `fido2` | both |
| A4b | Same, flags UP only (no PIN) | ssh-keygen: **Good** (the audit's warning); verifier: `refused no-user-verification` | both outcomes as stated |
| A4c | Same, flags 0 (no touch, no PIN) | ssh-keygen: Good; verifier: `refused no-user-presence` | both |
| A4d | Signers file after the end date: the software line past its `valid-before`, the `sk-` line valid | software signature refused, sk signature (UP+UV) accepted | both |
| A4e | For each sk signature, the flags the verifier read equal those ssh-keygen prints (`-vv`, "signature details: ... flags = 0x..") | equal | all equal |

### (b) Internal release class
| ID | Steps | Expected | Pass if |
|---|---|---|---|
| B0 | Make the internal root test key; check what is on disk; sign with a wrong passphrase | only the public key and the `age` file on disk (header `age-encryption.org/v1`, `scrypt` stanza); no clear secret key file anywhere under the trial; wrong passphrase: no signature written | all three |
| B1 | Build the release with the internal key, the ramdisk that trusts only it, the medium, and install unattended; boot the installed system | installer: "Signature Verified", sets installed, exit 0; first boot: `rc.securelevel` loads the list, vexec mode 2 with the list's count, securelevel 2 | all |
| B2a | Install from a directory holding OpenBSD's own `SHA256.sig` (8.0, verified under `upstream/openbsd-80-base.pub`) and OpenBSD's own `base80.tgz` and `man80.tgz` | installer prints "Signature check of SHA256.sig failed. PukaraBSD installs no unverified set.", exits non-zero, installs nothing | message, status, empty `/mnt` |
| B2b | Install from a directory signed with an unknown test key (same sets, same header) | as B2a | as B2a |
| B2c | Install from a directory signed with the internal key, header `class=production` | refused by the class check ("not a release of class internal"), installs nothing | as B2a with that message |
| B2d | Install from a directory signed with the internal key, no header (the alpha's format) | refused by the class check | as B2c |
| B2e | Verification-list check, on the booted image, for: the installed list (positive control); the list signed by an unknown key; OpenBSD's signed `SHA256` presented as the list; the list with `class=production`; with no header; the release manifest (`purpose=release-sets`) presented as the list | only the positive control passes; each other one refused with its reason | outcomes as stated |
| B2f | One boot with a list of `class=production` put in place in single-user mode | `rc.securelevel` refuses it: vexec mode stays 0 and the console says so (the alpha fails open here, R11; recorded, not fixed) | refusal shown at boot |
| B3 | The BN record: the record text (purpose, end date, replacement plan) in the results; on the machine `/etc/pukara/exceptions` and the login message show both departures; the signers file's end date equals the record's | the text is shown on the console at login; dates agree | all |

### Positive controls
A1 and A1b for every A2 refusal; A4a for A4b and A4c; B1 and the first line of B2e for every B2 refusal; A3's measurements each pair a working case with the refused one.

## Measured costs
Lines of code added; steps and passphrase entries per release; time to sign; reboots per change of keys; what a person does per approval.

## What cannot be tested here, and why
- **A real FIDO2 token** (decision AY: nothing bought): its PIN, touch, retry counter, attestation (open choice under AJ) and the token refusing to sign without its PIN. BLOCKED; A4 uses a software stand-in that computes the same signature format, which shows what the verifier checks, not what a token does.
- **The maintainer's existing arrangement of plan 23** (OpenPGP key on their token): not touched, by rule. `age` stands in.
- **The separate approval channel of decision Q** (a session no cell can reach): not built; the verifier is called directly.
- **Staff machines and real use:** no hardware, no staff. The internal class is shown on the QEMU image only.
- **Malware on the approver's computer reading the passphrase or using the agent:** reasoned from A3's measurements, not attacked.
