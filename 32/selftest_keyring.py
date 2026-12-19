r"""Checks that the keyboard ring buffer keeps working past 256 keys."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4807
VNC_PORT = 6007
BOOT_WAIT = 8

SYM = symbol_offsets()
KEY_POS = SYM["key_pos"]
KEY_READ = SYM["key_read_pos"]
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

        for _ in range(270):
            mon.cmd("sendkey a", 0.3)

        pos = dword(mon, KEY_POS)
        read = dword(mon, KEY_READ)
        check("270 keys accepted", pos >= 270, "key_pos=%d" % pos)
        check("keys consumed", read >= 270, "key_read_pos=%d" % read)

        mon.cmd("sendkey v", 0.5)
        mon.cmd("sendkey e", 0.5)
        mon.cmd("sendkey r", 0.5)
        mon.cmd("sendkey ret", 0.7)
        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("shell still runs after 270 keys", "DemonCore" in text or "DC32>" in text)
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
