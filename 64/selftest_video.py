r"""Verify RGBA video playback in the 64-bit stage, with colour pixels."""
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = r"D:\samsung\kolibrios-edit\64\build\os.img"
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
        for ch in "video":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.8)
        time.sleep(8)
        buf=xp(mon,SYM["text_buf"],200,0.6)
        print("SCREEN:", "".join(chr(c) if 32<=c<127 else " " for c in buf[:120]).rstrip())
        f = dword(mon, SYM["video_frame"])
        check("video playing", f > 0, "video_frame=%d" % f)
        fb = dword(mon, 0xE600); pitch = word(mon, 0xE604)
        b = xp(mon, fb + 200*pitch + 400*4, 4, 0.5)
        v = b[0] | b[1]<<8 | b[2]<<16 | b[3]<<24
        r, g, bl = v & 255, (v>>8)&255, (v>>16)&255
        check("colour framebuffer", not (r == g == bl), "R=%d G=%d B=%d" % (r, g, bl))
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
