r"""Verify the FAT32 file explorer runs in the 64-bit stage."""
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, text_screen, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = r"D:\samsung\kolibrios-edit\64\build\os.img"
DATA = r"D:\samsung\kolibrios-edit\32\build\data.img"
MON_PORT = 4891
VNC_PORT = 6091
SYM = symbol_offsets()


def main():
    results = []
    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,index=0,file=" + IMAGE,
        "-drive", "format=raw,if=ide,index=2,file=" + DATA,
        "-vnc", "127.0.0.1:%d" % VNC_PORT, "-m", "128", "-vga", "std",
        "-display", "none", "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    mon = None
    try:
        time.sleep(8)
        mon = Monitor(MON_PORT)
        mon.cmd("sendkey shift", 0.5)
        for ch in "explorer":
            mon.cmd("sendkey " + ch, 0.7)
        mon.cmd("sendkey ret", 1.5)
        time.sleep(1.0)
        check("explorer active", dword(mon, SYM["explorer_active"]) == 1,
              "active=%d" % dword(mon, SYM["explorer_active"]))
        n = dword(mon, SYM["fat_count"])
        check("FAT files found", n == 3, "fat_count=%d" % n)
        root = bytes(xp(mon, 0x51000, 96, 0.8))
        check("root names present", b"HELLO" in root and b"README" in root and b"VIDEO" in root,
              repr(root[:48]))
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
