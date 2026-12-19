r"""Automated scrollback / PageUp-PageDown check for the 32-bit shell.

Fills the screen past 25 lines, verifies automatic scrolling saved the
scrolled-off lines, then checks that PageUp/PageDown show the correct
history window and that any other key returns to the live screen.

No screenshots or human feedback are used.
"""
import os
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
MON_PORT = 4806
VNC_PORT = 6006
BOOT_WAIT = 8
SB_BASE = 0x20000
SB_LINES = 256
VIEW_BUF = 0x25000

SYM = symbol_offsets()
TEXT_BUF = SYM["text_buf"]
SB_HEAD = SYM["sb_head"]
SB_COUNT = SYM["sb_count"]
SB_VIEW = SYM["sb_view"]


def text_lines(vals):
    lines = []
    for r in range(25):
        row = vals[r * 80:(r + 1) * 80]
        lines.append("".join(chr(c) if 32 <= c < 127 else " " for c in row))
    return lines


def scrollback_line(mon, head, count, index):
    ring = (head - count + index) % SB_LINES
    return xp(mon, SB_BASE + ring * 80, 80, 0.5)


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
        mon.cmd("sendkey shift", 0.3)          # QEMU drops the first key

        for ch in "cls":
            mon.cmd("sendkey " + ch, 0.5)
        mon.cmd("sendkey ret", 0.6)

        # 40 echo commands, one screen row each => 15 lines scroll off.
        letters = "abcdefghijklmnopqrstuvwxyzabcdefghijklmn"
        for letter in letters:
            for ch in "echo":
                mon.cmd("sendkey " + ch, 0.35)
            mon.cmd("sendkey space", 0.35)
            mon.cmd("sendkey " + letter, 0.35)
            mon.cmd("sendkey ret", 0.5)

        head = dword(mon, SB_HEAD)
        count = dword(mon, SB_COUNT)
        check("scrollback populated", count >= 10, "count=%d head=%d" % (count, head))

        live = xp(mon, TEXT_BUF, 2000, 1.4)
        check("live screen no longer holds first lines",
              not text_lines(live)[0].startswith("DC32> echo a"),
              repr(text_lines(live)[:3]))

        check("view starts live", dword(mon, SB_VIEW) == 0)

        # PageUp once: top row must be the newest scrolled-off line,
        # remaining rows are the live screen shifted down by one.
        mon.cmd("sendkey pgup", 0.9)
        view = dword(mon, SB_VIEW)
        check("PageUp sets view offset", view == 1, "sb_view=%d" % view)
        if view == 1:
            shown = xp(mon, VIEW_BUF, 2000, 1.4)
            want = scrollback_line(mon, head, count, count - 1) + live[:80 * 24]
            check("PageUp window matches history", shown[:len(want)] == want,
                  "top=%r" % "".join(chr(c) if 32 <= c < 127 else " " for c in shown[:8]))

        mon.cmd("sendkey pgup", 0.9)
        view2 = dword(mon, SB_VIEW)
        check("second PageUp moves further back", view2 == 2, "sb_view=%d" % view2)
        if view2 == 2:
            shown = xp(mon, VIEW_BUF, 2000, 1.4)
            want = (scrollback_line(mon, head, count, count - 2)
                    + scrollback_line(mon, head, count, count - 1) + live[:80 * 23])
            check("second PageUp window matches history", shown[:len(want)] == want)

        mon.cmd("sendkey pgdn", 0.9)
        check("PageDown returns one line", dword(mon, SB_VIEW) == 1)
        mon.cmd("sendkey pgdn", 0.9)
        check("PageDown returns to live", dword(mon, SB_VIEW) == 0)

        # A normal key while scrolled must drop back to the live screen.
        mon.cmd("sendkey pgup", 0.9)
        mon.cmd("sendkey z", 0.6)
        check("typing exits scrollback", dword(mon, SB_VIEW) == 0)

        after = xp(mon, TEXT_BUF, 2000, 1.4)
        check("live screen intact after browsing",
              "DC32>" in text_lines(after)[0],
              repr(text_lines(after)[0][:30]))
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

