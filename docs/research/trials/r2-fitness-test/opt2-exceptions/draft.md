# R2, option 2: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`.

## The rule sentence
Unchanged: "Rule: when two or more options are viable, choose the most
secure, and record the rationale and the rejected options."

## The change BN needs before it can carry the option
BN today: "Exceptions to the founding rules have two levels, both visible:
an entry in this list for the project, an approved and logged operation on a
machine." Plan 01 limits it to D1 to D10. Five of the six decisions the
audit names (AF, BE, BP, BS, BX) are not founding rules, and BP has no
founding rule behind it at all. So option 2 needs BN widened first:

> | BN (amended) | **Exceptions to the founding rules and to the decisions in this list have two levels, both visible:** an entry in the exceptions table below for the project, an approved and logged operation on a machine. ... | (rest as today) |

## The exceptions table (one entry per departure, BN's form)
Each entry: the rule departed from; why; what it exposes; when it is looked
at again (plan 01). BN asks for a review date, not an end date; the column
says so. "Machine level" says whether each machine must make an approved
operation to depart.

| # | Rule | Why | Exposure | Looked at again | Machine level |
|---|---|---|---|---|---|
| E1 | AF: no suspend or hibernate | Laptops cannot be carried without a shutdown | Hibernation image on disk, encrypted (AES-XTS, no integrity); resumed state skips the boot chain; must ask the passphrase at resume once TPM sealing exists | When TPM sealing exists | Each laptop |
| E2 | BE: RSA-3072 or unsupported (only for a model whose firmware refuses 3072; PENDING the inventory) | Its user has no machine otherwise | RSA-2048 firmware link (about 112 bits) on that model | At each new firmware version of the model | Each machine of the model |
| E3 | BP: every protection on every tier-1 architecture at once | Three builders, two emulated and untried, for one maintainer | arm64 and riscv64 lag; stated in release notes | When a second maintainer or builder exists | None |
| E4 | BS: a new tool needs a reboot (agent hosts) | Each new tool stops every agent | What may run is the whole curated set, not what was installed; package entries stay cell-only | Each release | Each agent host |
| E5 | BS: package entries valid only in a cell (staff desktops) | The desktop, browser and office suite are packages; a cell has no display | Package code in the host context; a mechanism ("host class") that no option on record describes | Each release | Each desktop |
| E6 | D8: default-deny egress per user and label (people's sessions and their own development cells) | Browsers, mail and calls reach hosts no list can name | No exfiltration control for people's processes; the cell boundary alone carries D8 for agents | Yearly | Each machine with staff sessions |
| E7 | AJ: two FIDO2 tokens per person (AY: none can be bought) | Nothing can be approved | Software approval keys copyable by malware on the approving computer | When tokens can be bought | Each person |
| E8 | AK: offline token for the firmware link (AY) | No signed release reaches staff | A software key signs what staff machines boot | When a token can be bought | None |
| E9 | AH: a set we build and sign (desktop class) | One person cannot rebuild browsers | OpenBSD's binaries re-listed under our signature | Each release | None |
| E10 | H and securelevel 2: no writable removable disk | Backups and file exchange fail | Raw writes to one approved device by its FUSE server | When FUSE writes without the raw device | Each machine, each disk |
| E11 | AN: each step after the one before | Nothing reaches the use until step 7 | Prototypes used before the sanitizer and fuzzing exist | When step 3 exists | None |
| E12 | X: dedicated hardware before the first signed release (AY) | It costs money | The builder shares a machine with its former use | When hardware can be bought | None |
| E13 | BM: Codex and Crush only | The agent staff use may be neither | A Linux guest without decision V's inner cell layer | Each release | Each machine running one |
| E14 | D3, AC: DMA devices tier 2 without an IOMMU | Read literally, no disk in tier 1 (finding 38) | Internal devices trusted for DMA | When AC is done | None |
| E15 | BF: everything else refused | Operators have no operation for their own work (finding 20) | Operations that approve code by hash | Each release | Each operation |
| E16 | D9: measured boot by default (only for models without a TPM 2.0; PENDING the inventory) | No TPM driver, or no TPM | No measured boot on that model | When a TPM driver exists | Each machine of the model |

Not entries, and why: BX needs none while the development cell of R5 is
planned (if it is not, the entry would be "login shells drop the flag",
which BN's text does not forbid, see R2-G1); D7 needs a signed firmware set,
which is a precondition, not a departure; G, AS and Q need entries only if
staff desktops are in tier 1 (R3).
