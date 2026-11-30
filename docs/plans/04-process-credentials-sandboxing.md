# 04 Process, credentials & sandboxing
**Scope:** uid/gid model, setuid minimization, privsep framework, login classes, rdomains, session confinement.
**Upstream:** OpenBSD privsep daemons, login.conf, rdomain.
**Lessons:** privsep monitors must strictly validate (a4d3ad7540, 6ad7cb2bdf, 71c3cc0dfd).
**Decisions:** remove setuid binaries where possible (use doas/auth helpers); sessions start confined; daemons each own uid + pledge/unveil + chroot; shared privsep library with mandatory message validation.
**Tests:** privsep message fuzzers; setuid inventory check in CI (must equal allowlist).
**Resource control (decision T, 2026-11-30):** caps are enforced in the kernel on the cell tree (plan 26, decision S), not by a userland watchdog. Background: OpenBSD has nine per-process rlimits and a per-user process count, `RLIMIT_RSS` is not enforced, and nothing caps a group of processes; FreeBSD's rctl cannot be delegated and copies process rules at fork instead of capping the subtree ([survey, section 5](../research/agent-isolation-survey.md)).
- **Tree:** the human sets one cap for all agents, below the machine total. Each cell gets a share. A cell creating a sub-agent cell gives it part of its own share.
- **Rules (from cgroup v2 and illumos):** a child can only subdivide what it was given; nothing below a node can exceed that node's cap; a cell cannot raise its own cap; lowering needs no privilege; depth and number of child cells are bounded.
- **Resources, first set:** processes and threads, memory, CPU time, open files, and disk space for the workspace and snapshot store.
- **On exhaustion:** the request fails or the cell is stopped; other cells and the human's session are unaffected. The kill switch (plan 26, control 10) acts on a whole subtree.
- **VM cells** also get fixed memory and CPU counts from vmd.
- **Until the kernel accounting exists** no release may claim resource isolation between cells; per-user limits and VM caps are the only enforcement.
**Tests:** fork and memory exhaustion inside a cell and inside a sub-cell; attempts to raise a cap; accounting across exec and user-ID changes.
