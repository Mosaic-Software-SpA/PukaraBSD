# R10, option 2: nothing on staff machines until tokens can be bought

Test plan, written before the runs, on branch `trial/pol2-r10-wait` (from `d48e75f`, unchanged: this option adds no code). Trial track `pol2`. Test keys only.

## The option, in the audit's words
Third audit, section 5:
> **R10. Working within decision AY.**
> 1. **Interim software approval keys and an internal release class, each recorded under BN with an end date (recommended).** For: staff machines can be used before tokens are bought. Against: weaker keys for a while.
> 2. **Nothing on staff machines until tokens can be bought.** Against: no use until then.

Under option 2 the decisions stay as written: approval keys are FIDO2 with a PIN and a touch, two per person (AJ); the release root lives on a dedicated offline token (AK, AA); none of these is bought (AY). The alpha image, signed with test keys and "not for use", is the only release.

## What it must achieve
Keep every invariant by deploying nothing. The questions are what a staff machine can do in the meantime, whether anything fails open while waiting, and what the waiting costs.

## Environment
The trial's copy of the alpha image, unchanged (OpenBSD 8.0 with the prototype kernel, `enforce`, securelevel 2), booted with `vmslot` and `pkrsession.py`; the alpha's broker prototype (`/usr/pukara/bin/pukara-broker`) and its shipped workers, as installed.

## Tests
| ID | Steps | Expected | Pass if |
|---|---|---|---|
| W0 | Record securelevel, vexec mode and count, uid | 2, enforce, > 0, root | all hold |
| W1 | Start the broker with an empty signers file (option 2: only FIDO2 keys may be enrolled, and there are none); request `egress-allow example.org 443`; sign the approval text with an Ed25519 software key; `approve` | `request` answers `ok`; `approve` answers `refused bad-signature`; `status` stays `requested`; no worker runs | refusal code, state, the worker's output file absent |
| W1c | Positive control for W1: the same broker and request with that software key enrolled | `approve` answers `ok`, a dispatch runs the worker | shows that W1's refusal comes from the empty enrolment |
| W2 | What release a staff machine could install: the keys the image trusts (`/etc/signify`), what `/etc/pukara/release` says, and the comment of the release signature | only the TEST release key of PukaraBSD (plus OpenBSD's keys, which the alpha leaves in place); the release says "signed with TEST keys, not for use" | as stated: nothing exists that may go to a staff machine |
| W3 | The cost of waiting, from the audit and the decisions: which of section 3's seven blocking items stay blocked, which decisions wait on a purchase (AY's list), and for how long | items 4 and 5 stay blocked with no date; AJ, AK, X and a token for the App key wait | written down with references |

The common suite of R10 (tests A1 to A4 and B1 to B3 of option 1's plan) applies as follows: A1 and B1, the positive controls, cannot pass under this option by design, since no approval key and no release for staff can exist (W1, W2 show it); the refusals A2 and B2 hold trivially, because nothing is accepted; A3 (the weakness of a software key) does not arise; A4 (the FIDO2 path) is the same design as option 1's target and needs the same verifier check before any token arrives; B3 (a BN record) is not needed, since nothing departs from a decision.

## What cannot be tested here
Real tokens (none bought); real staff machines; the duration of the wait, which no decision fixes.
