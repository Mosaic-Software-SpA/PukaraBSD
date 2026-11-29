# 03 Syscall interface
**Scope:** pledge, unveil, syscall pinning (msyscall), ktrace, new syscalls policy.
**Upstream:** OpenBSD kern_pledge.c, vfs unveil, pinning commits (bceaf7c2a8, 861ef8390b).
**Lessons:** unveil+chroot hole (41b240397b), unveil unbounded resource (75aeab2820).
**Decisions:** every base binary pledged+unveiled; pledge promises minimal; new syscall requires threat review and pledge category; pinning mandatory for all dynamically linked binaries.
**Agent approvals:** OpenBSD pledge has no count parameter, and its restrictions cannot be widened. Do not add an `unpledge` escape. Plan 26 specifies a separate privileged broker and shared counted authorization, with narrowly pledged workers. If kernel mediation is needed to enforce a counted operation, it is new nouveauBSD functionality, not a feature of OpenBSD pledge.
**Tests:** regress for each promise; verify restrictions across fork and exec, including `execpromises`; negative tests for escapes; fuzz argument validation and counted-authorization enforcement.
