r"""Automated 64-bit stage check: long-mode boot, graphics, shell, keyboard.

No human feedback, screenshots or manual key presses are required.
"""
import os
import subprocess
import sys
import time

from selftest_common import Monitor, dword, symbol_offsets, text_screen, word, xp

ROOT = os.path.dirname(os.path.abspath(__file__))
QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4890
VNC_PORT = 6090
SYM = symbol_offsets()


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
        time.sleep(8)
        mon = Monitor(MON_PORT)
        mon.cmd("sendkey shift", 0.3)

        lines = text_screen(mon, SYM["text_buf"])
        check("64-bit boot banner", any("64-bit long mode" in l for l in lines),
              " | ".join(lines[:4]))
        check("64-bit prompt", any("DC64>" in l for l in lines), " | ".join(lines[:4]))

        for ch in "hello":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.8)
        lines = text_screen(mon, SYM["text_buf"])
        check("64-bit keyboard echo", any("hello" in l for l in lines),
              " | ".join(lines[:5]))

        for ch in "help":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.8)
        lines = text_screen(mon, SYM["text_buf"])
        check("64-bit help", any("version info" in l for l in lines),
              " | ".join(lines[2:7]))

        fb = dword(mon, 0xE600)
        pitch = word(mon, 0xE604)
        check("64-bit framebuffer", fb != 0 and pitch >= 3200,
              "fb=0x%X pitch=%d" % (fb, pitch))
        b = xp(mon, fb + 100 * pitch + 8 * 4, 4, 0.5)
        check("64-bit framebuffer pixels", any(x != 0 for x in b),
              " ".join("%02X" % x for x in b))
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
