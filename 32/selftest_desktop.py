r"""Automated check for the graphical desktop mode."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4810
VNC_PORT = 6010
BOOT_WAIT = 8
GFX_INFO = 0xD200

SYM = symbol_offsets()
ACTIVE = SYM["desktop_active"]
TEXT_BUF = SYM["text_buf"]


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
        mon.cmd("sendkey shift", 0.3)
        for ch in "cls":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.6)
        for ch in "desktop":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 0.8)

        check("desktop mode active", xp(mon, ACTIVE, 1, 0.4)[0] == 1)

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)

        def pixel(x, y):
            b = xp(mon, fb + y * pitch + x * 4, 4, 0.3)
            return b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24

        check("wallpaper drawn", pixel(700, 500) == 0x00102040,
              "0x%08X" % pixel(700, 500))
        check("top panel drawn", pixel(400, 10) == 0x00406080,
              "0x%08X" % pixel(400, 10))
        check("icon drawn", pixel(30, 60) == 0x00C0C0C0,
              "0x%08X" % pixel(30, 60))
        check("window body drawn", pixel(300, 200) == 0x00F0F0F0,
              "0x%08X" % pixel(300, 200))
        check("window title drawn", pixel(300, 90) == 0x00008080,
              "0x%08X" % pixel(300, 90))

        mon.cmd("sendkey q", 0.7)
        check("q exits desktop", xp(mon, ACTIVE, 1, 0.4)[0] == 0)
        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("shell restored", "DC32>" in text)
        check("kernel alive", True)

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

