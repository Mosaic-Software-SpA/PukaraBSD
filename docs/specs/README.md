# Specifications

This directory holds the written specifications of the interfaces that decision AO names in the [decision list](../plans/README.md), section "Specifications". Decision AO says each is specified before any code for it exists and is reviewed by a person under decision Z. The alpha pass departs from that (decisions AO and BT in the departures table of the [alpha plan](../plans/alpha-pass.md)): it writes short drafts beside the prototype code instead of before it. Each draft says what the prototype does and what the design still needs. None has been reviewed under decision Z, and none is a specification in the sense of decision AO until it has been. Decision BT's machine-checked models, TLA+ for the cell rules and the broker's counters and Tamarin later for the approval protocol, do not exist yet.

| Interface (decision AO) | File | State |
|---|---|---|
| Signed manifest format | [signed-manifest.md](signed-manifest.md) | Draft, alpha |
| Load-time verification list | [load-time-verification-list.md](load-time-verification-list.md) | Draft, alpha |
| Cell system calls | [cell-interface.md](cell-interface.md) | Draft, alpha |
| Broker protocol | [broker-protocol.md](broker-protocol.md) | Draft, alpha |
| Accounting interface | none | Not written: the prototype has only a per-cell process cap (decision T), which [cell-interface.md](cell-interface.md) describes. |
| Standing-policy language | none | Not written: the prototype broker has no standing policy, and the policy has no named key, rollback floor or counts yet ([second audit](../plans/second-audit.md), finding 21). |

The [second audit](../plans/second-audit.md) proposes further interfaces to specify: the egress proxy (finding 15), the machine-signed record (findings 2, 11) and the TPM policy (finding 2). None of them is in decision AO's list yet.

How each draft is laid out: a status line; purpose; scope; terms; the format or interface, exactly; the rules as numbered, testable statements; errors and what happens on each; how the alpha prototype differs or falls short; open questions, each with options, recommended first; references.
