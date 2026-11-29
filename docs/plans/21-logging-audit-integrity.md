# 21 Logging, audit & integrity
**Scope:** syslog, process accounting, audit trail, file integrity.
**Decisions:** append-only tamper-evident log (hash chain), remote forwarding, logs not writable/readable by agent-class; audit events: exec, credential use, elevation, policy changes, net egress denials; integrity via mtree + signed manifests, optionally veriexec-like kernel check (NetBSD idea).
**Tests:** log tamper tests; throughput under flood (log DoS resistance).
