# 04 Process, credentials & sandboxing
**Scope:** uid/gid model, setuid minimization, privsep framework, login classes, rdomains, session confinement.
**Upstream:** OpenBSD privsep daemons, login.conf, rdomain.
**Lessons:** privsep monitors must strictly validate (a4d3ad7540, 6ad7cb2bdf, 71c3cc0dfd).
**Decisions:** remove setuid binaries where possible (use doas/auth helpers); sessions start confined; daemons each own uid + pledge/unveil + chroot; shared privsep library with mandatory message validation.
**Tests:** privsep message fuzzers; setuid inventory check in CI (must equal allowlist).
