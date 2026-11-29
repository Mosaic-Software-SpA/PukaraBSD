# OpenBSD manual lessons for agent isolation

Research: upstream OpenBSD manual sources at
[`openbsd/src` revision `1cac7abf44afd71ec895848c675f1a695fad7a76`](https://github.com/openbsd/src/tree/1cac7abf44afd71ec895848c675f1a695fad7a76),
inspected 2026-11-29. Links below point to the live manuals; the pinned source
revision preserves the inspected text. These are design inputs, not evidence
that nouveauBSD has implemented or tested the proposed controls.

| Manual | Relevant behavior | Agent-workflow implication |
|---|---|---|
| [pledge(2)](https://man.openbsd.org/pledge.2) | Promises narrow only; no counter. `exec` without set `execpromises` can start the new program without pledge. Existing descriptors and broad promise groups matter. | Use pledge for least privilege, explicitly set `execpromises`, and use a separate shared counted broker for approved operations. |
| [unveil(2)](https://man.openbsd.org/unveil.2) | Lock the path view with `unveil(NULL, NULL)` or by dropping the unveil promise. Directory permissions cover descendants; non-directory paths are remembered by name and can be recreated. | Unveil only the needed workspace and worker resources, lock the policy, and independently bind approved targets to actual objects. Do not treat a pathname as immutable identity. |
| [doas.conf(5)](https://man.openbsd.org/doas.conf.5) | `cmd` and `args` constrain matching; `persist` caches authentication, `nopass` skips it, and `nolog` suppresses success logs. Last matching rule wins. | Avoid reusable authorization for agent work; deny these options in the agent elevation path. Matching arguments alone does not count operations or bound their side effects. |
| [ssh-add(1)](https://man.openbsd.org/ssh-add.1) | `-c` asks `ssh-askpass` for confirmation before key use. | Keep the human's agent socket inaccessible; ordinary askpass is not an independent action-bound or counted approval. Mediate any signing request separately. |
| [getrlimit(2)](https://man.openbsd.org/getrlimit.2) and [login.conf(5)](https://man.openbsd.org/login.conf.5) | Limits include CPU time per process, file size, open descriptors per process and process count per user. `RLIMIT_RSS` is not enforced. | Use distinct identities and restrictive hard limits as defense in depth. Test aggregate workload limits separately; do not rely on RSS or per-process CPU as aggregate quotas. |
| [rdomain(4)](https://man.openbsd.org/rdomain.4) | Routing domains have separate address spaces and routing tables; pf can pass traffic between them. | Place the workload in an isolated domain and explicitly deny forwarding and egress by default. Routing isolation does not confine files or credentials. |
| [pf.conf(5)](https://man.openbsd.org/pf.conf.5) | User matching covers TCP/UDP only and captures socket credentials when the socket is created. | Deny other protocols too; test inherited/passed sockets and do not claim pf already implements per-agent-label filtering. |

Plan and acceptance tests: [counted authorization](../plans/26-ai-agent-safeguards.md).
