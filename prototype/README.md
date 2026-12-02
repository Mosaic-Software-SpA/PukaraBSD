# Prototypes of the alpha pass. Not to be merged.

Everything under this directory was written during the alpha pass
([plan](../docs/plans/alpha-pass.md)) to find out what the plans miss. It was
written without the specification and the model that decision AO asks for, and
without the review that decision Z asks for. None of it enters `main` as it
is: each piece is written again under those rules (answer 4 of the alpha plan).

| Directory | What it tries | Plan |
|---|---|---|
| `common/` | SHA-256, the hash-chained journal, `pledge` and `unveil` wrappers | 21, 26 (decision BG) |
| `broker/` | counted approvals for typed operations | 26 (decisions BF, BG, BJ) |
| `egress-proxy/` | a default-deny proxy with an allow-list | 26 (decision R) |
| `snapstore/` | a content-addressed chunk store for workspace snapshots | 07 (decision P) |

Rules for the code here: Rust with the standard library only, no third-party
crates (nothing to vendor, decision W); no `unsafe` except the few calls into
libc that `common/` wraps, each with a comment that says why it is sound.
Tests run with `cargo test` on Linux and inside the OpenBSD guest.
