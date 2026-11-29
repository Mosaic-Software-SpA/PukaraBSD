# 20 Authentication
**Scope:** bsd_auth, login, doas, passwords, MFA.
**Lessons:** credential comparison bugs (14b5478676 pw_equal).
**Decisions:** doas only (no sudo); doas rules require human-presence token for sensitive targets; bcrypt/argon2 hashing; MFA (FIDO2) supported at login and elevation; lockout/backoff; constant-time comparisons; no credentials in argv/env.
**Tests:** auth fuzzing, timing tests, elevation-forgery tests with synthetic input.
