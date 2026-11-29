# 19 Userland base
**Scope:** shell, coreutils, daemons, installer, X/Wayland.
**Decisions:** minimal base; remove/skip risky tools (telnet, rsh, ftp client w/ unsafe features); every daemon privsep+pledge+unveil; terminal/escape-sequence handling hardened (8d5be67d2d OOB cursor fix lesson); no auto-execute of content (man, mail, files); shell rc/profile writes monitored.
**GUI:** display server runs unprivileged; per-client isolation; screen/keyboard capture of other clients blocked (see 26).
**Tests:** daemon pledge inventory; terminal-emulator fuzzing.
