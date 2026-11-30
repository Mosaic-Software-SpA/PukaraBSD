# 13 SSH & remote access
**Scope:** OpenSSH, sshd privsep, keys, agent.
**Upstream:** OpenSSH (portable not needed; native).
**Lessons:** privsep monitor enforcement (71c3cc0dfd); known_hosts write error propagation.
**Decisions:** two separate sshd instances, both off until setup enables them (decision AG): an administration instance, and a broker-only approval endpoint that never grants a shell (plan 26, decision Q). Each accepts only FIDO2 keys that require a PIN and a touch for every use (decision AJ, plan 23), and has its own configuration and key store. A console install enables what the installer is told to; a headless image enables key-only administration from provisioning data. Otherwise: no password auth; no key types other than the FIDO ones; ssh-agent requires per-use human confirmation and is not accessible to agent-class processes; no agent forwarding by default.
**Tests:** sshd config conformance, fuzz protocol, agent-access denial tests.

**Manual lesson:** `ssh-add -c` asks `ssh-askpass` to confirm key use, but that confirmation alone is not a trusted approval bound to an exact action or count. The agent sandbox receives no access to the human's SSH agent socket; any proposed mediated signing operation must use plan 26's separate counted authorization and validate the signing request and destination.
