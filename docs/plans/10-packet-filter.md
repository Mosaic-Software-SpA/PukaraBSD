# 10 Packet filter
**Scope:** pf, scrub, antispoof, per-user/per-label egress policy, DNS control.
**Upstream:** OpenBSD pf.
**Lessons:** pf ioctl off-by-one (d1628cb0d6).
**Decisions:** shipped ruleset = default-deny in and out; egress allowlisted per uid/label (agent class has tightest); config changes require elevation + audit; pf ioctls strictly bounds-checked.
**Tests:** ioctl fuzz; ruleset regression; leak tests (egress from denied labels).

**Upstream constraint:** pf's `user` matching applies only to TCP/UDP and uses credentials captured when a socket is created. Filtering by cell label is nouveauBSD work that follows from decision S (plan 26), not existing pf behavior. Deny other protocols and prevent inherited or passed sockets from bypassing the policy; test both.
