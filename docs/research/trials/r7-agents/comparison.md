# R7, agents as their vendors ship them: comparison

Third audit R7 (decisions BM and V). Option 1 (`trial/r7-pkgs-guest`): Codex and Crush as signed packages that run in cells, plus any other agent in a Linux guest under vmd. Option 2 (`trial/r7-pkgs-only`): the packaged agents only. Both results files are the evidence; nothing here goes beyond them.

| Test | Option 1 | Option 2 |
|---|---|---|
| G1a, G2a install | FAIL as built (dbus needs X11; also an out-of-memory stop in pkg_add); PASS with `xbase80` added (deviation) | FAIL as built (dbus needs X11); PASS with `xbase80` added |
| G1b to G2e, G3, G8 to G10 | Same packages, same results, except G3a: option 1's host reads were not measured (every read failed on `head -c` and was logged as refused); program output not captured (harness) | Same; option 2's rerun measured G3a: the cell reads world-readable host files (FAIL) |
| G4a vmm under TCG | No: `vmm0 ... unknown`, `/dev/vmm` not supported, with two CPU models | Not part of the option |
| G4b, G4c guest launcher, Linux agent | BLOCKED (no vmm on this host) | Not part of the option |
| G6d port maintenance | Two ports, Codex heavy (V8, 75 patches) | Same two ports, and nothing else |
| G7 Crush's licence | Open question for the maintainer | Same |

## What the trials showed in common
- The packaged agents install only with the X set, and the install changes `/etc` (a `_dbus` user, dbus and fonts configuration).
- They start in cells, and the host refuses them outside cells (`not immutable`, `not listed`). Changed code also runs in a cell (G9): cells confine, they do not verify.
- A cell can write `/tmp`, write to the host's log through `/dev/log`, and open a mode-666 socket (G3); these are findings for both options.
- A cell can read host files that everyone may read, among them `/etc/passwd`, the verification list and `/var/log/messages` (G3a, measured in option 2's rerun; option 1's run did not measure it).

## Verdict
**Option 2, packaged agents only, for now.** Option 1's only difference, the Linux guest, could not be run at all here: vmm does not work under TCG, so its cost, its isolation and whether a vendor's Linux agent works in it are unmeasured. Taking it would mean adopting an untested component. Option 2 is what both trials actually measured. Its known weaknesses are the two-port dependency (G6d) and Crush's licence (G7). Revisit option 1 when a machine with hardware virtualization can run G4a to G4c.

Not settled by either trial (NOT RUN, budget): what the agents print and whether they do useful work in a cell, because the output capture was broken; Codex's build time from the port.
