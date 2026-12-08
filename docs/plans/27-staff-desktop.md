# 27 Staff desktop
**Scope:** the staff desktop role of decision CA (2026-12-08): a machine a person works at, outside tier 1. Tier 1 is the agent host.
**Start condition:** the update path (CB) and each person's own cell (CC) work on the agent host, shown by the boot test. Until then this plan is a stub and staff keep their present desktops.
**What it has to decide:** the desktop itself ([third audit](third-audit.md) 6.3), tested on the business's laptops first; a host class of packages (BS) and whether OpenBSD's own packages may be listed again for it (AH); graphics drivers for the supported machines (plan 16); the approval screen (Q, path 2); laptops (AF, D7, H; decision CF keeps them as written for now); people's egress (D8); local models (AS); and the person's own cell on the desktop.

**The desktop (decision CX, 2026-12-08: option 1; third audit 6.3).** Options considered.
1. **labwc on Wayland, with programs that are not trusted started through its security-context socket.** For: the only one of the three where one user's programs can be kept apart at all; its browser ran; 1,735 files on the list, all immutable. Against: not fit as configured, since the confinement is not built; Wayland on OpenBSD is young; console switching for the reserved approval screen (Q) is untested. **Chosen.**
2. **Xfce on X11.** For: the most mature desktop on OpenBSD. Against: every X client can read every other client's keys and screen by design, so nothing can confine an agent's window; its browser never showed a page.
3. **GNOME or KDE Plasma.** For: what people know. Against: interpreters and root D-Bus services on the host; GNOME's session never started and Plasma could not be installed.

To show before a staff machine: a client started through the security-context socket is refused the overlay, the virtual keyboard and the window list; real graphics hardware; the approval screen.

**What the trials showed (2 to 6 December 2026, [option trials](../research/option-trials.md)).**
- **labwc on Wayland** ran with a terminal and Firefox ESR under enforcement at securelevel 2, with 1,735 files on the list and no refusal, and it kept two users apart. One user's programs were not kept apart: a program read keystrokes through an overlay and injected keys. Wayland's security-context socket withholds those protocols from a client started through it; that confinement of untrusted clients is not built or tested.
- **Xfce on X11** came up, but any X client can read every other client's keys and screen by design, and its browser never showed a page.
- **GNOME** installed but its session never started; it brings Python, LLVM and several root D-Bus services onto the host, and from a cell one of them changed `/etc/passwd`. KDE Plasma could not be installed in the guest's memory.
- Real graphics, a console switch and suspend need Intel or AMD hardware; the trials ran without a graphics device.
