# R10 (decision AY, no money): comparison and verdict

Trial track `pol2`. Option 1 on `trial/pol2-r10-interim-keys`, option 2 on
`trial/pol2-r10-wait`. Details and evidence: `opt1-interim-keys/results.md`
and `opt2-wait/results.md`. Both options were tested on the same alpha
base (OpenBSD 8.0 with the prototype kernel, vexec `enforce`, securelevel
2), with TEST keys only.

## The options as tested

**Option 1** (the audit's recommendation): interim software approval keys
and an internal release class, each recorded under BN with an end date.
Built as a working prototype: an approval verifier that runs on the image
with base tools (`ssh-keygen -Y verify` plus its own checks of machine,
expiry, nonce, enrolment end date and, for FIDO2 keys, the touch and PIN
flags); an internal root key kept encrypted at rest; a release whose two
signed lists name their purpose, class and key in a signed first line; an
installer that trusts only that key and that class; a boot-time check of
the verification list that requires both. The exception records BN-R10-1
and BN-R10-2 end on 2027-06-30 and are shown at login.

**Option 2**: nothing on staff machines until tokens can be bought. No
code; tested on the unchanged alpha image for what a staff machine can do
in the meantime (W0 to W2), with the cost of waiting from the audit and
the decisions (W3).

## Per test

| Test | Option 1, interim keys | Option 2, wait |
|---|---|---|
| Release key kept safe (B0.1 to B0.3) | PASS: key only as an `age` file; no clear copy found; wrong passphrase signs nothing | Not applicable: no release key for staff |
| A release reaches a machine (B1) | PASS: internal-class release installs; first boot verifies the list (`purpose=vexec-list class=internal`), enforce, securelevel 2 | By design none (W2: only the TEST key and OpenBSD's keys on the image) |
| Refusals (tamper control, B2a to B2d) | PASS: tampered set, OpenBSD's `SHA256.sig`, unknown key, `class=production` and no header are all refused, nothing installed | Hold trivially: nothing is accepted |
| Approvals (A1 to A4) | Not reported: the results file's session tables are still a placeholder | W1 FAIL against the plan as written (broker will not start with no key enrolled, so no request at all); W1c PASS (an enrolled software key works end to end) |
| Base state (W0) | B1's first boot: enforce, securelevel 2 | PASS: securelevel 2, enforce |
| Cost of waiting (W3) | Exception ends 2027-06-30 (BN-R10-1, BN-R10-2); FIDO2 upgrade needs no code change | Third audit items 4 and 5 blocked with no date; AJ, AK, X, AV, BC wait on purchases with no date |
| Code | +1081/-29 lines over 15 files | None (120-line test script) |

## Verdict

**Option 1, provisionally: its release half (b) is proved; its approval half
(a) still needs its session results.**

- **Security.** Option 1 gives up hardware keys for a bounded time: software
  approval keys and a passphrase-encrypted release key, each under a BN
  record that ends on 2027-06-30. The installer and the boot check refuse
  every release that is not of the internal class from the internal key
  (B2a to B2d). Option 2 gives nothing up on PukaraBSD machines, because
  there are none. Staff machines keep none of the invariants, and nobody
  has said for how long.
- **Soundness.** Option 1's release path behaves as designed in every
  B test. Deviations: `signify -C` cannot check a list that carries the
  class line (fix proposed, not built), and the key is in clear briefly in
  `/dev/shm` when it is made. The verifier's handling of the end date was
  corrected before the runs. Option 2's broker refuses everything when no
  key is enrolled and works once one is (W1, W1c). W1 failed only because
  the plan expected the refusal at a later step.
- **Fitness.** Option 1 lets a signed release reach staff machines now, for
  a passphrase per release and one `ssh-keygen -Y sign` per approval, with
  no second computer or token. Option 2 is not fit at all: no daily work
  happens on PukaraBSD until money is spent, and no decision sets a date.

## What remains open

- Option 1's approval sessions (A1 to A4): the results file has no table
  for them yet, and its rubric assessment is still empty. Until both exist,
  half (a) is unproved.
- A4 used a software stand-in for FIDO2. It shows how the verifier handles
  the flags. It cannot show a real token refusing to sign without a touch
  or a PIN.
- The `RELEASE-CLASS` design that would keep `signify -C` working.
- The real key arrangement (encrypted to the OpenPGP key on the existing
  token, as plan 23 does for the App key) was stood in for by a passphrase.
  It was not tested.
- Whether tokens are bought before 2027-06-30, the end date of BN-R10-1 and
  BN-R10-2.
