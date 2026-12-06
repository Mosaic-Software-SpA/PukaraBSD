# R11, purpose-release: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | PR-1, PR-2, PR-3 refused with positive controls; boot and installer runs not done; key not immutable |
| Ease of implementation | 4 | about 30 lines of scripts, no kernel change, worked on the first run; not rebuilt into an image |
| Ease of maintenance | 2 | own scripts only, but two new keys per release to make and guard |

Adjusted in review: security 4 to 3. The verifiers' commands ran on the build host only; no image was built or booted with the new keys, so part of the claim is analysis. See `docs/research/option-ratings.md`, "How the ratings were made comparable".
Adjusted in review: ease of maintenance 3 to 2. The scale puts a new key to guard at 2, and this adds two keys for each release. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- The sets' manifest offered as the list: refused (`build/trials/r11-purpose-release/build/logs/r11-purpose-pr-20261206T192147Z.log` line 9); baseline accepts it (line 4).
- The list offered as `SHA256.sig`: refused at the signature (line 10); baseline verifies the signature (line 5).
- A list signed with the next release's key: refused (line 11).
- Positive controls: the good list and sets pass (lines 7-8).
- Not run: a boot to `enforce` with the new list; a full installer run.
- Gap shared with every option: the public key in `/etc/signify` is not immutable here.
- Run on the host with the verifiers' own signify commands, not in a guest.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +3 -1, tools 0, build +27 -7, docs +103.
- What went wrong on the way: no fault.
- What still does not work: not checked through `make-release.py` and a booted image.
- One build-and-test cycle takes: under a minute on the host.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 3 lines (`rc.securelevel`).
- Work repeated for each release: make two new keys (`PUKARA_KEY_RELEASE=NN make-test-keys.sh`) and ship them.
- Keys or secrets added: two signing keys per release, both to guard.
- What breaks without notice: nothing in OpenBSD; signify's key check is stable.
- Automated test: `docs/research/trials/r11-security/purpose-release/run-pr-tests.sh` (host), not wired into the build.
