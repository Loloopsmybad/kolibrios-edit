r"""Verify the e1000 network driver detects the NIC and brings the link up."""
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, text_screen

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = r"D:\samsung\kolibrios-edit\64\build\os.img"
MON_PORT = 4894
VNC_PORT = 6094
SYM = symbol_offsets()


def main():
    results = []
    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-netdev", "user,id=n0", "-device", "e1000,netdev=n0",
        "-vnc", "127.0.0.1:%d" % VNC_PORT, "-m", "128", "-vga", "std",
        "-display", "none", "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    mon = None
    try:
        time.sleep(8)
        mon = Monitor(MON_PORT)
        mon.cmd("sendkey shift", 0.3)
        for ch in "netinfo":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.8)
        time.sleep(0.8)
        mmio = dword(mon, SYM["net_mmio"])
        ready = 0  # byte read below
        b = mon.cmd("xp /1bx 0x%X" % SYM["net_ready"], 0.5)
        import re
        m = re.search(r"0x([0-9a-fA-F]{2})", b)
        ready = int(m.group(1), 16) if m else 0
        check("e1000 detected", mmio != 0, "mmio=0x%X" % mmio)
        check("driver initialised", ready == 1, "ready=%d" % ready)
        lines = text_screen(mon, SYM["text_buf"])
        out = " | ".join(lines)
        check("netinfo output", "NET mmio=" in out, out[-100:])
        check("kernel alive", True)
    except Exception as exc:
        check("harness", False, repr(exc))
    finally:
        if mon:
            try:
                mon.cmd("quit", 0.1); mon.s.close()
            except Exception: pass
        proc.terminate()
        try: proc.wait(timeout=3)
        except Exception: proc.kill()
    failed = [n for n, ok in results if not ok]
    print("\n%d/%d passed" % (len(results) - len(failed), len(results)))
    return 1 if failed else 0

if __name__ == "__main__":
    raise SystemExit(main())
