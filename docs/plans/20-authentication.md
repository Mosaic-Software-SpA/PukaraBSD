# 20 Authentication
**Scope:** bsd_auth, login, doas, passwords, MFA.
**Lessons:** credential record comparison bugs (14b5478676: `pw_equal` ignored the password field, so a suspended chpass could overwrite a newer hash).
**Decisions:** doas only (no sudo); narrowly scoped approvals for sensitive targets; bcrypt/argon2 hashing; MFA (FIDO2) supported at login and elevation; lockout/backoff; constant-time comparisons; no credentials in argv/env. Agent access to privileged operations is mediated by the counted broker in plan 26, not a reusable doas session. Reject `nopass`, `persist`, `nolog`, and `keepenv` for this path.
**Limits:** FIDO2 touch and hardware-origin input are signals, not proof of human understanding. A trusted approval channel must display the operation, targets and count and bind authentication to that authorization; social engineering remains possible.
**Tests:** auth fuzzing, timing tests, forged or replayed approvals, count exhaustion, and elevation attempts with synthetic input.
