# 13 SSH & remote access
**Scope:** OpenSSH, sshd privsep, keys, agent.
**Upstream:** OpenSSH (portable not needed; native).
**Lessons:** privsep monitor enforcement (71c3cc0dfd); known_hosts write error propagation.
**Decisions:** sshd off by default; no password auth; FIDO2/sk keys (touch required) preferred; ssh-agent requires per-use human confirmation and is not accessible to agent-class processes; no agent forwarding by default.
**Tests:** sshd config conformance, fuzz protocol, agent-access denial tests.
