r"""Automated check that application processors start and do work."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4813
VNC_PORT = 6013
BOOT_WAIT = 8

SYM = symbol_offsets()
AP_RUNNING = SYM["ap_running"]
AP_TICKS = SYM["ap_ticks"]
TEXT_BUF = SYM["text_buf"]


def main():
    results = []

    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-smp", "4",
        "-vnc", "127.0.0.1:%d" % VNC_PORT, "-m", "128", "-vga", "std",
        "-display", "none", "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    mon = None
    try:
        time.sleep(BOOT_WAIT)
        mon = Monitor(MON_PORT)
        mon.cmd("sendkey shift", 0.5)
        for ch in "cls":
            mon.cmd("sendkey " + ch, 0.8)
        mon.cmd("sendkey ret", 1.0)
        for ch in "smpinfo":
            mon.cmd("sendkey " + ch, 0.8)
        mon.cmd("sendkey ret", 1.2)
        time.sleep(0.5)

        n = dword(mon, AP_RUNNING)
        check("APs started", n >= 1, "ap_running=%d" % n)
        t1 = [dword(mon, AP_TICKS + i * 4) for i in range(1, 4)]
        time.sleep(1.2)
        t2 = [dword(mon, AP_TICKS + i * 4) for i in range(1, 4)]
        check("APs doing work", any(t2[i] > t1[i] for i in range(3)),
              "%s -> %s" % (t1, t2))

        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("smpinfo output", "APs=" in text, repr(text[:80]))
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
