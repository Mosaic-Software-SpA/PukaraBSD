# R10, option 1 (interim keys and an internal release class): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 2 | Outside attacks held on the image, but root approved its own request through the unprotected signers file |
| Ease of implementation | 2 | Over 1,000 lines in all; one portability fault made every approval fail on the image until fixed |
| Ease of maintenance | 2 | Own code only, but two kinds of key to guard and an enrolment line per approver |

## How secure the method is
- Release class: OpenBSD's key, an unknown key, `class=production` and no header were all refused by the installer (B2a to B2d) and at boot (B2e). The positive controls B1 and B2e.e1 passed (`results.md`, release table; `notes/runs/r10-s1b.log`).
- Approvals, on the image at securelevel 2 under enforce: no key enrolled, a changed request, an expired request, a replay, another machine, another namespace, a key past its end date and malformed requests were all refused. Positive controls A1 and A1b were accepted (`notes/runs/r10-s1b.log`, `notes/runs/r10-s2b.log`).
- A4: the verifier refuses sk signatures without user presence or verification. `ssh-keygen -Y verify` calls them Good (`notes/runs/r10-s2b.log`).
- The FIDO2 key in A4 is a software stand-in. It shows the logic, not the token's protection of the key.
- Got through: root on the machine added its own key to `/etc/pukara/approval-signers` and approved its own request (`notes/runs/r10-s3.log:16`). The file is not flagged and not on the verification list. Fixing this is a change to the implementation, not the method: list the file, or give it schg. Hence 2.
- Shown by design: a copied interim key file approves (A3a). The passphrase falls to 20 guesses in 8 s at `-a 16` (A3c).
- Not run: B2f, root replacing the whole file, replay after deleting a nonce (test fault), a real token.

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +0 -0; image +104 -1; tools +504; build +473 -28; docs +817.
- Fault (option): OpenBSD's `od -tu1` prints `010`. The last-byte check refused every request on the image. The host dry runs had passed (`notes/diag.log`).
- Fault (harness): `signify` O_NOFOLLOW refused the trial's symlinked `.sig` (`notes/progress.md`).
- Fault (harness): two sessions started in the same second shared one throwaway layer (`notes/runs/r10-s2-collided.log`).
- Fault (test): A3d.plain did not reach the agent. R.replace wrote a line that breaks the file's rules.
- Still not working: the image carries the old verifier. The fix ran from the session input through `sh`.
- One image session takes about 2 minutes. An image build takes about 6.5 minutes.

## How easy it is to maintain
- Patch to OpenBSD's own files: none. The ramdisk's `install.sub` is edited by a build job (`jobs/ramdisk.sh`).
- Own code that ships: 104 image lines. The verifier and the request maker (411 lines) would ship too.
- Each release: the internal root key's passphrase is typed twice.
- Each person: one signers line, with an end date. The lines are renewed or replaced when the BN record ends.
- Keys added: the internal root key (encrypted at rest) and one interim key per approver, a plain file.
- Breaks without notice: the base tools' output format (the `od` fault). Only an on-image run catches it, not the host dry run.
- Automated test: the session scripts under `tests/` and `make-image.py check-class`. They are not yet part of the boot test.
