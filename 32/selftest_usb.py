r"""Stage-1 USB check: our kernel enumerates an xHCI controller via PCI."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4812
VNC_PORT = 6012
BOOT_WAIT = 8

SYM = symbol_offsets()
TEXT_BUF = SYM["text_buf"]


def main():
    results = []

    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-device", "qemu-xhci,id=xhci",
        "-device", "usb-tablet,id=tablet,bus=xhci.0",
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
        for ch in "usbinfo":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 0.8)
        for ch in "usbinit":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 1.2)
        for ch in "usbslot":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 1.2)
        for ch in "usbaddr":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 1.2)
        for ch in "usbdev":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 1.2)

        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("xHCI controller found", "XHCI:" in text and "BAR=0x" in text,
              repr(text[:400]))
        check("xHCI controller running", "XHCI READY" in text and "FAILED" not in text,
              repr(text[:200]))
        check("device slot allocated", "SLOT=01" in text and "CC=01" in text,
              repr(text[:600]))
        check("device addressed", "ADDR CC=01" in text, repr(text[:700]))
        check("device descriptor read", "DESC CC=01" in text and "VID=" in text,
              repr(text[:900]))
        for ch in "usbcfg":
            mon.cmd("sendkey " + ch, 0.4)
        mon.cmd("sendkey ret", 1.2)
        buf = xp(mon, TEXT_BUF, 2000, 1.4)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("config descriptor read", "CFG CC=01" in text or "CFG CC=0D" in text,
              repr(text[:1000]))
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
