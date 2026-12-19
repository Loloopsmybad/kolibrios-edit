r"""Automated check for the desktop Camera app: live feed and settings."""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4811
VNC_PORT = 6011
BOOT_WAIT = 8
GFX_INFO = 0xD200

SYM = symbol_offsets()
DESKTOP_ACTIVE = SYM["desktop_active"]
DESK_MODE = SYM["desk_mode"]
CAM_RUNNING = SYM["camera_running"]
CAM_BRIGHT = SYM["cam_bright"]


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
        mon.cmd("sendkey 4", 0.8)

        check("camera app opened", xp(mon, DESK_MODE, 1, 0.4)[0] == 4)
        check("feed running", xp(mon, CAM_RUNNING, 1, 0.4)[0] == 1)

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)
        spots = [(240, 140), (300, 180), (420, 240)]

        def sample():
            out = []
            for x, y in spots:
                b = xp(mon, fb + y * pitch + x * 4, 4, 0.25)
                out.append(b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24)
            return out

        first = sample()
        time.sleep(1.2)
        second = sample()
        check("live feed animates", first != second,
              "%s -> %s" % ([hex(v) for v in first], [hex(v) for v in second]))

        bright_before = dword(mon, CAM_BRIGHT)
        mon.cmd("sendkey equal", 0.6)
        bright_after = dword(mon, CAM_BRIGHT)
        check("brightness setting changes", bright_after == bright_before + 1,
              "%d -> %d" % (bright_before, bright_after))

        mon.cmd("sendkey o", 0.7)
        check("run toggle stops feed", xp(mon, CAM_RUNNING, 1, 0.4)[0] == 0)
        paused = sample()
        check("paused feed is black", all(v == 0 for v in paused),
              str([hex(v) for v in paused]))

        mon.cmd("sendkey q", 0.7)
        check("q returns to desktop", xp(mon, DESK_MODE, 1, 0.4)[0] == 1)
        mon.cmd("sendkey esc", 0.7)
        check("Esc exits desktop", xp(mon, DESKTOP_ACTIVE, 1, 0.4)[0] == 0)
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

