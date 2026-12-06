# R6, option 2 (package lists added by approval, at the next boot): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | K1-K3 held with controls; K5 and the key-swap attack that broke R5 option 2 were not run |
| Ease of implementation | 3 | 405 own lines, worked in its first guest run, but the build took a second implementation round |
| Ease of maintenance | 2 | A package key to guard, and an approval plus a reboot for each package request |

## How secure the method is
- Held: approved `rg` refused before the reboot, as root at securelevel 2; runtime `vexec-add` refused (K1; r6-twoboot log :19, :23).
- Held: boot 2 runs it, with control (:74).
- Held: a request signed with the wrong key refused at boot (K2; :67).
- Held: a package changed after signing refused; one-byte copy refused (K3; :67, :86).
- Not run: K4, K5, K6, K8, C1, G1.
- Not run: root replacing the package key (comparison.md line 26). Rests on analysis.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +70 -1, tools +0, build +335 -0, docs +139; 5 commits.
- Fault: first commit (b439ed3) had no approval, staging or rc.securelevel step. Option's; done in fdf8a5d.
- Fault: symlinked SHA256.sig, shared with option 1. Test harness's.
- The two-boot run passed at its first attempt (94aac27).
- Still not working: nothing seen; most tests not run.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 70 image lines (rc.securelevel step); 335 build lines.
- Work for each package: a signed approval and a reboot.
- Work for each release: relock the packages and re-sign lists against the new base.
- Keys or secrets added: a package key; its protection from root is untested.
- Breaks without notice: the rc order of the next-boot step; twoboot.py would catch it.
- Automated test: yes, notes/twoboot.py driven by notes/chain.sh, not in the release build.
