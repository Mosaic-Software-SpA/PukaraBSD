# R10, option 2: nothing on staff machines until tokens can be bought — results

Branch `trial/pol2-r10-wait`, from `d48e75f`. This option adds no code: the
only additions are the test plan (`d8d9d2c`) and the session script
`tests/session-w.sh` (`c5397f4`, 120 lines). Test keys only (one throwaway
Ed25519 key, made and removed inside the guest).

## Results

| ID | Result | Evidence |
|---|---|---|
| W0 | PASS | securelevel=2; mode=enforce hashes=798; uid=0 | `build/logs/session-r10-wait-w2-20261203T103248Z.out`, `notes/session-w2.log` |
| W1 | FAIL (as written; see below) | the broker does not start with an empty signers file: "pukara-broker: not started: configuration: the signers file is empty: nobody could approve". No request can be made, so neither the expected `refused bad-signature` nor the state `requested` could be seen; no worker ran | `build/logs/session-r10-wait-w2-20261203T103248Z.out`, `notes/session-w2.log` |
| W1c | PASS | with the software key enrolled: request `ok`, approve `ok ... approved=1 left=1 key=SHA256:l1k8...`, dispatch `ok ... status=exit:0`, the worker wrote `example.org:443` | `build/logs/session-r10-wait-w2-20261203T103248Z.out`, `notes/session-w2.log` |
| W2 | PASS | `/etc/signify`: `pukara-test-release.pub` and OpenBSD's keys only; `/etc/pukara/release`: "status=alpha prototype, signed with TEST keys, not for use"; the list's signature: "verify with pukara-test-release.pub" | `build/logs/session-r10-wait-w2-20261203T103248Z.out`, `notes/session-w2.log` |
| W3 | PASS (desk analysis, below) | `docs/plans/third-audit.md` section 3, items 4 and 5; `docs/plans/README.md`, decisions AJ, AK, AV, AY, X |

The common R10 suite (option 1's A1 to A4 and B1 to B3) does not apply as
tests here: its positive controls A1 and B1 cannot pass under this option by
design (no approval key and no release for staff may exist), and its
refusals hold trivially because nothing is accepted at all. W1 is A2's
refusal in its only form under this option; W2 is B1's answer.

## W3: the cost of waiting

Section 3 of the third audit lists the items that block the use (the
staff's daily machines). Under option 2:

- **Item 4, "no signed release can reach staff machines while no money is
  spent" (AK, AY), stays blocked, with no date.** AK puts the release root
  on a dedicated offline token generated on an air-gapped machine; X wants
  dedicated build hardware before the first signed release. Both are
  purchases, and decision AY sets no end.
- **Item 5, "approvals need two FIDO2 tokens per person, and a second
  computer" (AJ, Q, AY), stays blocked, with no date.** Every operation the
  broker guards (egress, tools, snapshots, exports) needs an approval, and
  W1 shows that with no key enrolled each one is refused.
- Items 1 to 3 and 6 (desktop, update path, people's own code, laptops) do
  not depend on money, but none of them reaches a staff machine either,
  since there is no release for one (item 4). The work can go on in test
  machines only.
- Decisions that wait on a purchase (AY's own list): AJ (approval tokens),
  AK (the release root's token), X (the dedicated build machine), AV's
  token of its own for the App key, and BC (commit signing in a FIDO2
  token). None has a date.

So the cost is the whole use: staff keep their present machines, outside
every PukaraBSD invariant, for a period nobody has fixed. Nothing fails
open in the meantime (W1, W2), because nothing is offered.

## Deviations from the plan

- **W1's expected outcome was wrong about where the refusal happens.** The
  plan expected the broker to accept the request and refuse the approval.
  It refuses earlier: with nobody enrolled it does not start at all
  ("the signers file is empty: nobody could approve"). Recorded as FAIL
  against the plan as written. What the option claims, that nothing can be
  approved on a staff machine, holds even more strongly: no request can be
  made either. W1c, the positive control, shows that the same software key,
  once enrolled, works end to end.
- **The first run of the session stopped after W0** (`build/logs/session-r10-wait-w-20261203T061318Z.out`):
  OpenBSD's ksh predefines the alias `stop='kill -STOP'`, so the function
  `stop()` was a syntax error. Renamed (`333a7f9`) and run again; the
  results above are from the second run.

## Assessment by the rubric

- **Security.** The invariants hold on PukaraBSD machines only because
  there are none: no release may go to a staff machine (W2) and no
  approval can be given: the broker will not even start without an
  enrolled key (W1). The staff's machines, meanwhile, keep none
  of the invariants. Nothing fails open while waiting.
- **Soundness.** What exists behaves as designed: the broker refuses every
  approval when no key is enrolled, and the same request is approved once
  a key is (W1c), so the refusal comes from the enrolment and from nothing
  else.
- **Fitness.** None: a person can do no daily work on PukaraBSD, for a
  period no decision fixes (W3). The maintainer's cost is nil now, and all
  of the work is still to do when tokens arrive.

Verdict: see `../comparison.md` on `trial/pol2-r10-interim-keys`.
