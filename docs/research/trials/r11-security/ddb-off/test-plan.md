# Trial r11-ddb-off: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-ddb-off` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, item 18 and section 5, R11: "set `ddb.panic=0`". OpenBSD ships `ddb.panic=1`: a panic stops in the kernel debugger, which can read all memory, including the disk key; whoever is at the console then has it. `check-sysctl.sh` lists `ddb.panic 1` "as shipped by OpenBSD; listed so that a change is seen".

## What it must achieve
1. After boot, `ddb.panic=0` and `ddb.console=0`, and root at securelevel 2 cannot raise either.
2. Nobody at the console can enter the debugger on a running system (no `sysctl ddb.trigger`, no serial BREAK).
3. A panic reboots (after a crash dump) instead of stopping in the debugger.
4. The gate expects the new values.

## Design to be tested
A site file `/etc/sysctl.conf` with `ddb.panic=0` and `ddb.console=0` (`/etc/rc` applies it at securelevel 0, before the level rises; above 0 both can only be lowered). `check-sysctl.sh` expects `ddb.panic 0` and `ddb.console 0`.

Alternatives considered:
| Option | For | Against |
|---|---|---|
| **`/etc/sysctl.conf` (chosen)** | OpenBSD's own place; no kernel change | a root who can boot single-user gets the debugger back (but has the console anyway) |
| a kernel without `DDB` | no debugger at all | another kernel configuration; loses crash diagnosis in development |
| set them in `rc.securelevel` | next to the securelevel | later than needed; `sysctl.conf` is where people look |

## Environment
- Baseline: the alpha image.
- New: the alpha image with this `/etc/sysctl.conf` put in place in single-user mode, then a normal boot (faithful: the file is not listed or flagged, and `/etc/rc` applies it exactly as in a rebuilt image). The new `check-sysctl.sh` is run with `sh` from the test disk.
- Debugger cases at securelevel 0 run in single-user mode on throwaway layers; `ddb>` on the serial console is the evidence.

## Test cases
- **DO-0.** `sysctl ddb.panic ddb.console kern.securelevel` after boot (baseline: 1, 0, 2; new: 0, 0, 2).
- **DO-1.** At securelevel 2: `sysctl ddb.panic=1` and `sysctl ddb.console=1`; the values read back afterwards (refusal judged by the outcome).
- **DO-2.** At securelevel 2: `sysctl ddb.trigger=1`: no `ddb>` on the console. Positive control at securelevel 0: `sysctl ddb.console=1; sysctl ddb.trigger=1` gives `ddb>`, `continue` resumes.
- **DO-3.** Serial BREAK on the console port at securelevel 2: no `ddb>`. Sent with QEMU's `chardev-send-break` only if the guest harness exposes a monitor; otherwise NOT RUN.
- **DO-4.** What a panic does, in single-user mode: enter the debugger as in DO-2, `call panic(version)`: with `ddb.panic=1` the console shows `panic:` and `ddb{N}>` again (the machine stays stopped in the debugger); with `ddb.panic=0` it dumps and reboots (QEMU runs with `-no-reboot`, so it exits).
- **DO-5.** The gate: new `check-sysctl.sh` exits 0 on the new image and reports `ddb.panic` on the baseline.

## What this trial cannot test
- Real hardware consoles (keyboard break sequences); the serial line is the console here.
- The rebuilt image (see Environment).
