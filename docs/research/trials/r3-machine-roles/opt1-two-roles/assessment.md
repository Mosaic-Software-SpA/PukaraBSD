# R3, option 1 (two machine roles): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | By analysis: the agent host keeps the four invariants; one recorded departure (approving desktops with software keys). |
| Ease of implementation | 4 | By analysis: 3 rows rewritten, 1 new row, a plan stub and a threat-model change; nothing in the image. |
| Ease of maintenance | 4 | By analysis: one image and one package set until the desktop plan starts. |

## How secure the method is
- A paper trial: no guest was run (results.md, opening).
- The agent host keeps the four invariants as the alpha does, with R11's gaps (results.md, R3-T4).
- One departure: present desktops approve agents' requests with software keys while R10 lasts.
- Malware on an approving computer could then approve; recorded in BY and the threat model.
- Consistency and the positive control pass (R3-T5, R3-PC).
- Not run: the desktop evidence E1 to E9 is left to the orchestrator (R3-E).
- No claim of this option needs a desktop to work (results.md, Assessment).
- Rated 3: holds on analysis, with one recorded weakness that R10's hardware keys would close.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +267.
- Commits: three (test plan, draft and application, results). No fault recorded.
- To adopt: rows G, AS, Q rewritten; row BY added; plan 27 stub; THREAT_MODEL.md amended.
- 12 work items, no cycle; first useful machine at W6 (R3-T2).
- What is open: the TPM driver for R4's rollback floor is unplaced (R3-T2).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Repeated work: none new; one image and one package set.
- Staff desktops stay on their present systems; their security is outside PukaraBSD.
- Keys or secrets added: software approval keys on the desktops while R10 lasts.
- What breaks without notice: nothing new in OpenBSD.
- Automated test: no.
