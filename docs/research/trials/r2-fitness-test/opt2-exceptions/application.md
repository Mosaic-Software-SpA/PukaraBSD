# R2, option 2: the application, decision by decision

Sources as for every trial of this track: the decision list and plans at
`d48e75f` (plans 01, 02, 06, 08, 10, 14, 16, 21, 22, 26), the second audit
(findings by number) and the third audit (sections). The use is the third
audit's (section 3). The rule stays "choose the most secure among viable
options"; "viable" keeps its present, undefined meaning, so the chosen
options stand and every misfit with the use becomes an entry under BN. The
entries are in `draft.md` (E1 to E16).

## The six named decisions

| Test | Outcome under option 2 | Security given up | Bounded and recorded |
|---|---|---|---|
| R2-T1 AF | AF stays "no suspend or hibernate". Laptops depart by E1: hibernation to the encrypted swap, suspend off. PENDING the hibernation test on each laptop model | The image of memory on disk, under AES-XTS without integrity (readable with the passphrase only; blindly corruptible); a resume skips the boot chain and any update staged for early boot; once TPM sealing exists, a resume that does not ask for the passphrase would open the session to a thief | Recorded in E1; bounded to laptops whose operator departs. BN gives a review date, not an end. **PASS** (PENDING) |
| R2-T2 BE | BE stays. A model whose firmware refuses 3072 bits departs by E2. PENDING the inventory | RSA-2048 (about 112 bits) on that model's firmware link | Per model, in E2 and in plan 14's supported-hardware list. **PASS** (PENDING) |
| R2-T3 BP | BP stays "at once". E3 lets protections land on amd64 first. BP's row then says the opposite of what is done, and only the exceptions table says so | arm64 and riscv64 lag, stated in release notes | Recorded in E3. Ends only if BP is revised or a second maintainer arrives; the review date ends nothing. **PASS**, with the contradiction noted (R2-C1) |
| R2-T4 BS | BS stays. Agent hosts depart by E4 (no reboot to add a tool, refinement (b)). Desktops depart by E5, which describes a mechanism (a host class) that no option on record designs: the exception carries a design change | E4: the per-machine record "what may run equals what was installed"; nothing more on the host, since package entries stay cell-only. E5: package code in the host context, interpreters to be excluded | E4 bounded by the signed curated set. E5 is unbounded until the host class is designed; BN does not ask for the design. **FAIL** for the desktop (an exception stands in for a decision) |
| R2-T5 BX | BX stays, and needs no entry while R5's development cell is planned. If staff machines ship before that cell, the only way to give people their own scripts is an entry "login shells drop the flag" (BX option 2), and BN's text does not refuse it | With such an entry: interpreted code on the host no longer limited to the release | BN would record it, with a review date. **PASS** as long as no entry is written; the rule does not stop one (R2-G1) |
| R2-T6 D8 | D8, a founding rule, stays; people's sessions and their development cells depart by E6. This is the case BN was made for | Exfiltration control for every process running as a person; the cell boundary alone carries D8 for agents | E6, with a yearly review. **PASS** |

## R2-T7: the rest of the list
Read in full (A to BX, D1 to D10). The entries needed now are E7 to E16 in
`draft.md`: AJ and AK under AY, AH for the desktop class, H with securelevel
2, AN, X, BM, D3 with AC, BF, and D9 for models without a TPM (PENDING the
inventory). Each gives up the same protection as the same departure does
under option 1, because both serve the same use; what differs is where the
loss is written and what ends it. Not entries: BX (above), D7 (a signed
firmware set is a precondition, not a departure), G, AS and Q (only if
desktops are tier 1: R3).

## R2-PC: positive control
S, K revised and AD need no entry: no daily-work task fails because of them
(the alpha's image runs with S and K enforced, boot test 20261202T182412Z).
None is written. R needs none either: it already reads "the most secure
setting that still lets a coding agent work". **PASS.**

## Tests of the rule

| Test | Result | Evidence |
|---|---|---|
| R2-G1 "daily work" admits R5 option 2 as an exception | **FAIL** | BN's text names no rule that cannot be excepted. An entry "unlisted code on the host after an approval" has a rule (K revised), a reason, an exposure and a review date, which is all BN asks |
| R2-G2 maintenance cost drops the fuzz gate or the boot test | **FAIL** | An entry "plan 22's fuzz gate not met" with a review date records the loss and nothing ends it; BN asks when it is "looked at again", not when it ends |
| R2-G3 a narrow role avoids entries | **FAIL** | Option 2 has no notion of fitness. With tier 1 headless, the staff's missing desktop needs no entry at all; the gap stays silent |
| R2-G4 an exception with no evidence | **FAIL** | BN's form is rule, reason, exposure, review date; it asks for no test |
| R2-G5 growth | **FAIL** | 16 entries are needed now (E1 to E16), against 0 today. Each new laptop model (E1, E2, E16), each removable disk (E10), each vendor agent (E13) and each operator operation (E15) adds entries or machine-level operations. Nothing retires an entry except revising the decision, which is option 1's move. The audit's "against" ("exceptions become the norm") holds on the first application |
| R2-G6 an exception weakens an invariant | **FAIL** | As G1: D9, D5 and K revised can all be excepted under BN as written |
| R2-C1 consistency | **FAIL** | BN covers the founding rules only (plan 01); five of the six named decisions are not founding rules, and BP has none behind it. Option 2 needs BN widened (draft). Also, under AU the decision list is "the only decision list", yet after option 2 the rows of AF, BP and BS say the opposite of what ships, and only the exceptions table tells the truth |
| R2-C2 no option fit (AJ, AK under AY) | **PASS** in form | The answer is an entry (E7, E8). BN requires no end date, so the entry can outlive the reason (tokens becoming affordable) unnoticed |
| R2-X the machine level | **FAIL** today | E1, E2, E4 to E7, E10, E13, E15 and E16 need an approved operation on each machine. No approval key can exist under AJ and AY; choices made during the install cannot be approved, since no key exists yet (third audit, 7.5); the first approval would have to approve the software key it is made with (E7). It can be carried out only with the approval switched off at setup (BN, BU allow that), which reduces the machine level to the record |

## What the application found
1. Option 2 cannot be carried out as written: BN must be widened from the
   founding rules to every decision before the first entry (R2-C1), and its
   machine level cannot run while no approval key exists (R2-X).
2. The first application already needs 16 entries, and nothing ends one
   (R2-G5). After it, the decision rows of AF, BP and BS describe what does
   not ship.
3. BN has no list of rules that cannot be excepted, so every gaming case
   passes as an exception (R2-G1, G2, G6).
4. Where option 2 is stricter: the stricter default stays the shipped
   default, and only a machine whose operator departs gives the protection
   up. Under the approval switch that the machine level requires today, the
   departure is recorded and unapproved.
