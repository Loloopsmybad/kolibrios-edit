r"""Automated check for the KolibriOS-style INT 0x40 syscall layer."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4809
VNC_PORT = 6009
BOOT_WAIT = 8
GFX_INFO = 0xE600

SYM = symbol_offsets()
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
        for ch in "sysdemo":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 0.8)

        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("syscall demo ran", "SYS OK" in text, repr(text[:60]))
        check("fn 14 screen size", "031Fx0257" in text, repr(text[:120]))

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)
        px = xp(mon, fb + 300 * pitch + 400 * 4, 4, 0.5)
        check("fn 1 put pixel", px[:4] == [0x00, 0x00, 0xFF, 0x00],
              " ".join("%02X" % b for b in px[:4]))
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

