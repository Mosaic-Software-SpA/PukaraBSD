# 10 Packet filter
**Scope:** pf, scrub, antispoof, per-user/per-label egress policy, DNS control.
**Upstream:** OpenBSD pf.
**Lessons:** pf ioctl off-by-one (d1628cb0d6).
**Decisions:** shipped ruleset = default-deny in and out; egress allowlisted per uid/label (agent class has tightest); config changes require elevation + audit; pf ioctls strictly bounds-checked.
**Tests:** ioctl fuzz; ruleset regression; leak tests (egress from denied labels).

**Upstream constraint:** pf's `user` matching applies only to TCP/UDP and uses credentials captured when a socket is created. Filtering by cell label is PukaraBSD work that follows from decision S (plan 26), not existing pf behavior. Deny other protocols and prevent inherited or passed sockets from bypassing the policy; test both.

**Open: outbound traffic of people's sessions on the host (founding rule D8; third audit, item 7 and section 7.5; options written on 2026-12-09).** Options, recommended first.
1. **D8 as written: default deny for everything on the host, people's sessions included. `pf.conf` ships with the release, is on the verification list (CV), and setup asks nothing about it.** What goes out is the egress proxy (DO) and the host's own named services. For: on the agent host a person administers and approves from another computer (CA) and needs no outbound traffic from a session on the host; nothing leaves by a path that is not named. Against: a person at the host's console can fetch nothing; the staff desktop needs an answer of its own (plan 27).
2. **Default deny for cells; people's sessions may go out, with inbound closed** (the third audit's recommendation). For: ordinary use works. Against: a subverted session on the host can send anything anywhere.
3. **A question at setup.** For: each machine as its operator wants. Against: a security default becomes a choice made once by whoever installs.
