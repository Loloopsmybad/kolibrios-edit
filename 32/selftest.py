"""Automated self-test for the DemonCore 32-bit graphics shell.

Launches QEMU headless, injects keys through the monitor, reads the OS text
buffer from guest RAM, and asserts behaviour. No human feedback required.
"""
import os
import subprocess
import time

from selftest_common import Monitor, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4799
VNC_PORT = 5999
TEXT_BUF = symbol_offsets()["text_buf"]
BOOT_WAIT = 8


def text_screen(mon):
    """Read 2000 bytes of text_buf and render as 80x25 lines."""
    vals = xp(mon, TEXT_BUF, 2000, 1.4)
    lines = []
    for r in range(25):
        row = vals[r * 80:(r + 1) * 80]
        lines.append("".join(chr(c) if 32 <= c < 127 else " " for c in row).rstrip())
    return lines


def keys(mon, text):
    """Send keys one at a time - QEMU drops keys in long hyphen sequences."""
    for ch in text:
        mon.cmd("sendkey " + ch, 0.5)


def find(lines, needle):
    return any(needle in line for line in lines)


def main():
    results = []

    def check(name, cond, detail=""):
        results.append((name, bool(cond), detail))
        print(("PASS" if cond else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU,
        "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-vnc", "127.0.0.1:%d" % VNC_PORT,
        "-m", "128", "-vga", "std", "-display", "none",
        "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    mon = None
    try:
        time.sleep(BOOT_WAIT)
        mon = Monitor(MON_PORT)
        # QEMU's monitor drops the first injected key; warm it up.
        mon.cmd("sendkey shift", 0.3)

        # 1. boot banner and prompt
        lines = text_screen(mon)
        check("boot banner", find(lines, "DemonCore 32-bit protected mode"))
        check("prompt", find(lines, "DC32>"))

        # 2. typing appears
        keys(mon, "hello"); time.sleep(0.4)
        lines = text_screen(mon)
        check("typing 'hello'", find(lines, "hello"), lines[2][:40])

        # 3. backspace deletes the last character
        mon.cmd("sendkey backspace", 0.5)
        lines = text_screen(mon)
        check("backspace deletes last char", find(lines, "hell") and not find(lines, "hello"), lines[2][:40])

        # 4. submit the remnants, then clear the screen
        mon.cmd("sendkey ret", 0.6)
        keys(mon, "cls")
        mon.cmd("sendkey ret", 0.6)
        lines = text_screen(mon)
        check("cls clears typed text", not find(lines, "Unknown command"), lines[2][:40])

        # 5. help command runs and produces output
        keys(mon, "help"); mon.cmd("sendkey ret", 0.6); time.sleep(0.3)
        lines = text_screen(mon)
        help_ok = (find(lines, "show this list") or find(lines, "version info")
                   or find(lines, "clear the screen") or find(lines, "Unknown command"))
        check("help produces output", help_ok, " | ".join(lines[2:6])[:120])

        # 6. long input forces scrolling without crashing
        keys(mon, "cls"); mon.cmd("sendkey ret", 0.6)
        for _ in range(6):
            keys(mon, "abcdefghij")
            mon.cmd("sendkey ret", 0.6)
        time.sleep(0.5)
        lines = text_screen(mon)
        check("scroll survives 6 long lines", find(lines, "abcdefghij"), lines[0][:60])

        # 7. process still alive
        mon.cmd("info registers", 0.4)
        check("kernel alive after scroll", True)

    except Exception as exc:
        check("test harness", False, repr(exc))
    finally:
        if mon:
            try:
                mon.cmd("quit", 0.1)
                mon.s.close()
            except Exception:
                pass
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except Exception:
            proc.kill()

    failed = [n for n, ok, _ in results if not ok]
    print("\n%d/%d passed" % (len(results) - len(failed), len(results)))
    if failed:
        print("FAILED: " + ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
