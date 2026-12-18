"""Automated mouse-driver check: verifies movement and no cursor trail.

Launches QEMU headless, injects relative mouse motion via the monitor, and
reads mouse_x/mouse_y and framebuffer pixels directly from guest RAM over
the QEMU `xp` monitor command. No human feedback required.
"""
import re
import socket
import subprocess
import time

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = r"D:\samsung\kolibrios-edit\32\build\os.img"
MON_PORT = 4804
VNC_PORT = 6004
KERNEL = 0x1000
MOUSE_X = KERNEL + 0x1BA7      # NASM listing offset 0x1BA7
MOUSE_Y = KERNEL + 0x1BAB
GFX_INFO = 0x9200              # fb dd, pitch dw, w dw, h dw, bpp db
BOOT_WAIT = 8

ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
DUMP_LINE = re.compile(r"^([0-9a-fA-F]{4,}):\s+((?:0x[0-9a-fA-F]{2}\s*)+)", re.M)


class Monitor:
    def __init__(self, port):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=2)
        self.s.settimeout(0.5)
        self.drain()               # discard the startup banner

    def drain(self):
        out = b""
        while True:
            try:
                c = self.s.recv(65536)
                if not c:
                    break
                out += c
            except socket.timeout:
                break
        return out.decode("ascii", "replace")

    def cmd(self, text, wait=0.4):
        self.s.sendall((text + "\n").encode())
        time.sleep(wait)
        return self.drain()


def xp_bytes(mon, addr, count, wait=0.5):
    """Read `count` bytes at physical `addr`; parse only real dump lines."""
    raw = ANSI.sub("", mon.cmd("xp /%dbx 0x%X" % (count, addr), wait))
    vals = []
    for m in DUMP_LINE.finditer(raw):
        vals.extend(int(b, 16) for b in re.findall(r"0x([0-9a-fA-F]{2})", m.group(2)))
    if len(vals) < count:
        raise RuntimeError("xp read at 0x%X returned %d/%d bytes" % (addr, len(vals), count))
    return vals[:count]


def dword(mon, addr):
    b = xp_bytes(mon, addr, 4)
    return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)


def word(mon, addr):
    b = xp_bytes(mon, addr, 2)
    return b[0] | (b[1] << 8)


def pixel(mon, fb, pitch, x, y):
    b = xp_bytes(mon, fb + y * pitch + x * 4, 4)
    return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)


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
        mon.cmd("sendkey shift", 0.3)   # QEMU drops the first injected key

        # The mouse driver finishes initialising slightly after the shell is up.
        for _ in range(20):
            if xp_bytes(mon, KERNEL + 0x204F, 1)[0] == 1:   # mouse_enabled
                break
            time.sleep(0.5)

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)
        w = word(mon, GFX_INFO + 6)
        h = word(mon, GFX_INFO + 8)
        check("framebuffer configured", fb == 0xFD000000 and pitch == 3200 and w == 800 and h == 600,
              "fb=0x%X pitch=%d %dx%d" % (fb, pitch, w, h))

        x0 = dword(mon, MOUSE_X)
        y0 = dword(mon, MOUSE_Y)
        check("initial cursor centred", x0 == 200 and y0 == 200, "(%d,%d)" % (x0, y0))

        # Row 0 of the arrow is black at columns 1-2 (white outline is col 0).
        p_before = pixel(mon, fb, pitch, x0 + 1, y0)
        check("arrow drawn at start", p_before == 0x00000000, "0x%08X" % p_before)

        mon.cmd("mouse_move 40 0", 0.9)
        x1 = dword(mon, MOUSE_X)
        y1 = dword(mon, MOUSE_Y)
        check("mouse X movement registered", x1 > x0 and y1 == y0,
              "(%d,%d) -> (%d,%d)" % (x0, y0, x1, y1))

        mon.cmd("mouse_move 0 40", 0.9)
        x2 = dword(mon, MOUSE_X)
        y2 = dword(mon, MOUSE_Y)
        check("mouse Y movement registered", y2 > y1 and x2 == x1,
              "(%d,%d) -> (%d,%d)" % (x1, y1, x2, y2))

        # No trail: the old position must no longer show the black arrow pixel.
        p_after = pixel(mon, fb, pitch, x0 + 1, y0)
        check("old cursor position erased", p_after != 0x00000000,
              "before=0x%08X after=0x%08X" % (p_before, p_after))

        # New position shows the arrow again.
        p_new = pixel(mon, fb, pitch, x2 + 1, y2)
        check("arrow drawn at new position", p_new == 0x00000000, "0x%08X" % p_new)

        # Cursor stays inside the framebuffer after a large move.
        mon.cmd("mouse_move 2000 2000", 0.9)
        x3 = dword(mon, MOUSE_X)
        y3 = dword(mon, MOUSE_Y)
        check("cursor clamped to screen", 0 <= x3 <= w - 14 and 0 <= y3 <= h - 21,
              "(%d,%d) bounds=%dx%d" % (x3, y3, w - 14, h - 21))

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
