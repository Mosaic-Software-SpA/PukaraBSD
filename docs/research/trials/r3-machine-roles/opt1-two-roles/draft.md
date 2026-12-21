# R3, option 1: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`. Row letters:
BY is the next free one at `d48e75f`; each trial's draft stands alone.

## New row
> | BY | **Two machine roles.** Tier 1 is the agent host: headless, text console and serial, administered and approved from other computers. The staff desktop is a role of its own with its own plan (plan 27), outside tier 1; its work starts when the update path (R4) and each person's own cell (R5) work on the agent host. Until then staff keep their present desktops, and reach the agent host from them. | The first useful machine is the agent host. Staff desktops stay outside PukaraBSD for a while, and they become the computers that approve agents' requests (Q), so their integrity is part of the threat model meanwhile. Plan 27 decides graphics drivers, a host class of packages, laptops (AF, D7, H), people's egress (D8) and the desktop's approval screen. |

## Revised rows
> | G | **Graphics and desktop belong to the staff desktop role (BY), out of tier 1** (plan 16, plan 27). | Tier 1 is text console and serial. Plan 27 starts when R4 and R5 work. |

> | AS | **Tier 1, the agent host, is headless and uses remote models by default; the model provider is a named party in the threat model.** | `THREAT_MODEL.md`. Local models are plan 27's question, or an optional set valid in cells (third audit 6.6). |

## `THREAT_MODEL.md`, line 23 (today: "Tier 1 is headless: text console and serial only, with graphics and desktop in a second phase (decision G).")
> Tier 1 is the agent host (decision BY): headless, text console and serial
> only. Staff desktops are a separate role with its own plan; until it
> starts, people use their present computers, which approve agents' requests
> and are therefore in scope as the approving side: an attacker who controls
> a person's present computer can approve what that person can approve.

## Plan 27, staff desktop (a stub: scope and start condition only)
> **Start condition:** the update path (R4) and each person's own cell (R5)
> work on the agent host, shown by the boot test. **Scope:** the desktop
> (third audit 6.3, tested on the business's laptops first), a host class of
> packages (BS) and their re-listing (AH), graphics drivers for the
> supported machines (plan 16), the approval screen (Q path 2), laptops
> (AF hibernation, D7 Wi-Fi firmware, H removable disks), people's egress
> (D8), and the person's own cell on the desktop.
