# Licensing
- **Our own work (decision Y, 2026-11-30):** everything written for this repository, code and documents, is under the ISC licence (`LICENSE` at the repository root), copyright Mosaic Software SpA, the owner of this operating system. Keep ISC for all source added here. Commits carry a `Signed-off-by` line certifying the Developer Certificate of Origin. Imported code keeps its original licence and headers.
- Base: BSD-2/3, ISC, MIT, public domain only. Preserve all headers.
- Toolchain exception: LLVM is Apache-2.0 with LLVM exceptions and is already in OpenBSD base. Rust and its standard library are offered under MIT or Apache-2.0; we take them under MIT. Vendored crates must be available under a base-permitted licence (decision W).
- Excluded from base: GPL, LGPL, CDDL (e.g. ZFS/dtrace) - reviewability/compat of license; build tools separate.
- Process: license scan in CI; imports require NOTICE entry.
- Firmware blobs: separate package, redistribution terms checked, hash-pinned.
- **Open: the legal standing of agent-written work in our own tree.** OpenBSD and NetBSD decline or restrict machine-generated code because its copyright position is unclear (plan 24, decision AR). Most of this repository is written with agents and carries a Mosaic Software SpA copyright notice (decision Y). This is a legal question and needs a lawyer, not an engineer. Options, recommended first:
  1. Take legal advice before the first release on what the notice may claim for agent-written work. Until then keep provenance exact: every agent-written commit says so, as now, and nothing agent-written is offered upstream. For: decided by someone qualified; nothing irreversible meanwhile. Against: cost; an open question until then.
  2. Require that the trusted computing base be written by people, with agents reviewing and testing only. For: no doubt about authorship where it matters most, and that code could be offered upstream. Against: much slower.
  3. Leave it. For: no work. Against: the licence grant on agent-written parts may rest on a copyright that does not exist, and that code can never go upstream.

  Note (decision AY, 2026-11-30): no money is spent for now, so the advice in option 1 cannot be bought yet. Its interim rule is what is followed meanwhile: provenance stays exact and nothing agent-written is offered upstream. The licence of Crush, one of the two first supported agents (decision BM), is a second question for the same adviser: it restricts competing use, and whether we may ship it has to be answered before anything is distributed (plan 15).
