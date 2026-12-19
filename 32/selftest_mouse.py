"""Automated mouse-driver check: verifies movement and no cursor trail.

Launches QEMU headless, injects relative mouse motion via the monitor, and
reads mouse_x/mouse_y and framebuffer pixels directly from guest RAM over
the QEMU `xp` monitor command. No human feedback required.
"""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4804
VNC_PORT = 6004
SYM = symbol_offsets()
MOUSE_X = SYM["mouse_x"]
MOUSE_Y = SYM["mouse_y"]
MOUSE_ENABLED = SYM["mouse_enabled"]
GFX_INFO = 0xA200              # fb dd, pitch dw, w dw, h dw, bpp db
BOOT_WAIT = 8


def pixel(mon, fb, pitch, x, y):
    b = xp(mon, fb + y * pitch + x * 4, 4)
    return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)


def main():
    results = []

    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-vnc", "127.0.0.1:%d" % VNC_PORT, "-m", "128", "-vga", "std",
        "-display", "none", "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    mon = None
    try:
        time.sleep(BOOT_WAIT)
        mon = Monitor(MON_PORT)
        mon.cmd("sendkey shift", 0.3)   # QEMU drops the first injected key

        # The mouse driver finishes initialising slightly after the shell is up.
        for _ in range(20):
            if xp(mon, MOUSE_ENABLED, 1)[0] == 1:
                break
            time.sleep(0.5)

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)
        w = word(mon, GFX_INFO + 6)
        h = word(mon, GFX_INFO + 8)
        check("framebuffer configured", fb == 0xFD000000 and pitch == 3200 and w == 800 and h == 600,
              "fb=0x%X pitch=%d %dx%d" % (fb, pitch, w, h))

        x0 = dword(mon, MOUSE_X)
        y0 = dword(mon, MOUSE_Y)
        check("initial cursor centred", x0 == 200 and y0 == 200, "(%d,%d)" % (x0, y0))

        # Row 0 of the arrow is black at columns 1-2 (white outline is col 0).
        p_before = pixel(mon, fb, pitch, x0 + 1, y0)
        check("arrow drawn at start", p_before == 0x00000000, "0x%08X" % p_before)

        mon.cmd("mouse_move 40 0", 0.9)
        x1 = dword(mon, MOUSE_X)
        y1 = dword(mon, MOUSE_Y)
        check("mouse X movement registered", x1 > x0 and y1 == y0,
              "(%d,%d) -> (%d,%d)" % (x0, y0, x1, y1))

        mon.cmd("mouse_move 0 40", 0.9)
        x2 = dword(mon, MOUSE_X)
        y2 = dword(mon, MOUSE_Y)
        check("mouse Y movement registered", y2 > y1 and x2 == x1,
              "(%d,%d) -> (%d,%d)" % (x1, y1, x2, y2))

        # No trail: the old position must no longer show the black arrow pixel.
        p_after = pixel(mon, fb, pitch, x0 + 1, y0)
        check("old cursor position erased", p_after != 0x00000000,
              "before=0x%08X after=0x%08X" % (p_before, p_after))

        # New position shows the arrow again.
        p_new = pixel(mon, fb, pitch, x2 + 1, y2)
        check("arrow drawn at new position", p_new == 0x00000000, "0x%08X" % p_new)

        # Cursor stays inside the framebuffer after a large move.
        mon.cmd("mouse_move 2000 2000", 0.9)
        x3 = dword(mon, MOUSE_X)
        y3 = dword(mon, MOUSE_Y)
        check("cursor clamped to screen", 0 <= x3 <= w - 14 and 0 <= y3 <= h - 21,
              "(%d,%d) bounds=%dx%d" % (x3, y3, w - 14, h - 21))

    except Exception as exc:
        check("harness", False, repr(exc))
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

    failed = [n for n, ok in results if not ok]
    print("\n%d/%d passed" % (len(results) - len(failed), len(results)))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())

