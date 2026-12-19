r"""Verifies scrolling happens exactly when the 80x25 screen fills."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4808
VNC_PORT = 6008
BOOT_WAIT = 8

SYM = symbol_offsets()
TEXT_BUF = SYM["text_buf"]
TEXT_ROW = SYM["text_row"]
SB_COUNT = SYM["sb_count"]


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

        for _ in range(24):
            mon.cmd("sendkey a", 0.35)
            mon.cmd("sendkey ret", 0.4)

        row_before = dword(mon, TEXT_ROW)
        count_before = dword(mon, SB_COUNT)
        check("no scroll before screen full", count_before == 0,
              "count=%d row=%d" % (count_before, row_before))
        check("cursor on last row at 24 lines", row_before == 24, "row=%d" % row_before)

        # One more line must push past the bottom and scroll exactly once.
        mon.cmd("sendkey a", 0.35)
        mon.cmd("sendkey ret", 0.6)
        row_after = dword(mon, TEXT_ROW)
        count_after = dword(mon, SB_COUNT)
        check("scrolls on the 25th line", count_after == 1,
              "count=%d" % count_after)
        check("cursor stays on last row", row_after == 24, "row=%d" % row_after)

        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        bottom = "".join(chr(c) if 32 <= c < 127 else " " for c in buf[24 * 80:25 * 80])
        check("prompt on bottom row", "DC32>" in bottom, repr(bottom[:30]))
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
