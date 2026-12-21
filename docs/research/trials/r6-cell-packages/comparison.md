# R6 (packages for cells): comparison of the two options

Written by the orchestrator after the settling runs of 6 December 2026. The evidence is in each option's
`results.md`; every result used here was checked against the raw guest output that the results file names.

| | Opt. 1: listed in advance | Opt. 2: by approval, from the next boot |
|---|---|---|
| When a package becomes runnable on the host | At once. Root at securelevel 2 installs it with `pkg_add`, flags its files and runs it (K1, K5) | Only after an approved request and a reboot (K1) |
| Before that | not applicable | Refused, for root too; loading its list at run time is refused as well (K1). A control program set up the same way ran |
| Bad input | A copy with one byte changed is refused (K3a); a file is refused until it is immutable (K4a) | A request signed with the wrong key, and a request changed after signing, are both refused at boot while a good one installs (K2, K3). A copy with one byte changed is refused |
| What a root attacker gains at run time | Any package on the list, with no approval and no reboot: python and node were installed and ran (K5) | Nothing until the next boot |
| Other findings | python's `ctypes` does not work on the host: the kernel refused about 119,000 mappings of a file that is not immutable, and the call hung. `pkg_delete` leaves the flagged file on disk (K6a) | none recorded |
| Not run | K2, K8, G1, and the cell half of C1 | K4–K8, and C1/G1 |

## Verdict

**Option 2, by approval from the next boot.**

- **Security.** Option 2 keeps the rule that nothing new runs on the host without an approval and a boot. Option 1
  works as designed, and its design lets root widen the host at run time to anything on the list, a JIT-capable
  interpreter included.
- **Soundness.** Both do what they say in the tests that ran. Option 2's three decisive tests pass with a positive
  control.
- **Fitness.** Option 1 needs no reboot; option 2 costs one reboot for each package request.

**Before adopting option 2:** try against its package key the attack that broke R5 option 2 (root swaps the key and
approves for itself, H5). It was not tested here.

## Still open

- Whether a package works inside a cell (C1's cell half, G1), for both options.
- Option 2: K4–K8.
