# 15 Packages, ports & updates
**Scope:** pkg tools, ports tree, binary patching (syspatch-like), update channel.
**Decisions:** all artifacts signify-signed with offline root; reproducible builds; ports build in sandboxed/unprivileged environment; no network at build after fetch; transparency log of released artifacts; no install scripts running as root without confinement; minimal default package set.
**Tests:** signature failure/rollback tests, reproducibility diffing.
