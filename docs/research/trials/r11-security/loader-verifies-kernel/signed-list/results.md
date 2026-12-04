# R11, the loader verifies the kernel. Option B (a signed kernel list): results

Branch `trial/r11l-signed-list`: test plan `d561159`, implementation `9b30cb3` (patch of 2,111 lines including unchanged signify copies, `sign-kernel-list.sh`, a test driver and guest scripts). The trial has no `build/logs` and no `notes/progress.md`. Test keys and a signed list (`kernels-1.sig`, sequence 1) were made, but no log shows the loader built or booted.

## Results
| Case | Result |
|---|---|
| K1 listed kernels boot | NOT RUN (budget) |
| K2 tampered `/bsd` refused | NOT RUN (budget) |
| K3 unlisted kernel refused; K3a changed list, K3b other key, K3c sequence below floor, K3d no list, K3e no purpose line | NOT RUN (budget) |
| K4 bypass attempts | NOT RUN (budget) |
| K5 Secure Boot refuses an unsigned or changed loader | NOT RUN (budget) |
| K6 costs | NOT RUN (budget). Only the patch size is known |

## Rubric (static only)
- **Security**: as designed, it gives what option A gives, and adds two things: a rollback floor for lists, and new kernels without a new loader. It also adds a second key, the kernel-list key, whose theft lets an attacker start any kernel until the loader is replaced. A list that is not signed, or is signed by another key, is meant to be refused (K3a, K3b); none of this is shown.
- **Soundness**: Ed25519 verification and a list parser in the loader are more pre-kernel code, run on input from the unencrypted disk. None of it has run.
- **Fitness**: it fits kernel updates between releases, which PukaraBSD does not make today. Its patch is 2,111 lines, signify copies included, against 324 for option A.

**Recommendation:** do not adopt now. Keep it for when kernels are updated between releases, and run the test plan first.
