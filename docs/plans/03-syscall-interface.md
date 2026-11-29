# 03 Syscall interface
**Scope:** pledge, unveil, syscall pinning (msyscall), ktrace, new syscalls policy.
**Upstream:** OpenBSD kern_pledge.c, vfs unveil, pinning commits (bceaf7c2a8, 861ef8390b).
**Lessons:** unveil+chroot hole (41b240397b), unveil unbounded resource (75aeab2820).
**Decisions:** every base binary pledged+unveiled; pledge promises minimal; new syscall requires threat review and pledge category; pinning mandatory for all dynamically linked binaries.
**Add:** "label-aware" pledges (agent class, plan 26) and a human-presence-gated `unpledge-ish` escalation path (no widening without elevation).
**Tests:** regress for each promise; negative tests for escapes; fuzz argument validation.
