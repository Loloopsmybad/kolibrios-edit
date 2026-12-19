r"""Pixel-level text-overlap check for the 32-bit VBE shell.

Drives QEMU headlessly, types characters, erases them, then compares every
pixel of the rendered cells against the embedded 8x16 font bitmap. Stale
pixels from an earlier glyph (overlap) are detected as mismatches.

No screenshots or human feedback are used.
"""
import os
import re
import subprocess
import time

from selftest_common import Monitor, dword, symbol_offsets, word, xp

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
ROOT = os.path.dirname(os.path.abspath(__file__))
IMAGE = os.path.join(ROOT, "build", "os.img")
FONT = os.path.join(ROOT, "kernel", "font.asm")
SYM = symbol_offsets()
TEXT_BUF = SYM["text_buf"]
GFX_INFO = 0xD200
MON_PORT = 4805
VNC_PORT = 6005
BOOT_WAIT = 8
FG = 0x00FFFFFF
BG = 0x00000030
CHAR_W, CHAR_H = 8, 16


def font_bitmaps():
    s = open(FONT, "r", errors="replace").read()
    data = [int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{2})", s)]
    if len(data) < 128 * 16:
        raise RuntimeError("font too short: %d bytes" % len(data))
    return data


def cell_pixels(mon, fb, pitch, col, row=0):
    """Return 16 rows of 8 pixels; successive glyph rows are `pitch` apart."""
    rows = []
    for y in range(CHAR_H):
        addr = fb + (row * CHAR_H + y) * pitch + col * CHAR_W * 4
        rows.append(xp(mon, addr, CHAR_W * 4, 0.12))
    return rows


def check_cell(name, rows, ch, font, results):
    bits = font[ord(ch) * CHAR_H:ord(ch) * CHAR_H + CHAR_H] if ch else [0] * CHAR_H
    mismatches = 0
    first = None
    for y, row in enumerate(rows):
        for x in range(CHAR_W):
            got = row[x * 4] | row[x * 4 + 1] << 8 | row[x * 4 + 2] << 16 | row[x * 4 + 3] << 24
            want = FG if (bits[y] & (0x80 >> x)) else BG
            if got != want:
                mismatches += 1
                if first is None:
                    first = (x, y, got, want)
    ok = mismatches == 0
    results.append((name, ok))
    detail = "" if ok else "mismatches=%d first=%s" % (mismatches, first)
    print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))


def main():
    results = []

    def check(name, ok, detail=""):
        results.append((name, bool(ok)))
        print(("PASS" if ok else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    font = font_bitmaps()
    proc = subprocess.Popen([
        QEMU, "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-vnc", "127.0.0.1:%d" % VNC_PORT, "-m", "128", "-vga", "std",
        "-display", "none", "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    mon = None
    try:
        time.sleep(BOOT_WAIT)
        mon = Monitor(MON_PORT, timeout=0.25)
        mon.cmd("sendkey shift", 0.3)          # QEMU drops the first key

        # Clear the screen, then render 'ab', erase both, render 'xy'.
        mon.cmd("sendkey c", 0.5)
        mon.cmd("sendkey l", 0.5)
        mon.cmd("sendkey s", 0.5)
        mon.cmd("sendkey ret", 0.6)
        for ch in "ab":
            mon.cmd("sendkey " + ch, 0.5)
        for _ in range(2):
            mon.cmd("sendkey backspace", 0.5)
        for ch in "xy":
            mon.cmd("sendkey " + ch, 0.5)

        # The shadow buffer must hold exactly 'xy' at row 0, cols 0-1.
        buf = xp(mon, TEXT_BUF, 80, 0.3)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        base = text.find("xy")       # prompt may precede the typed text
        check("text buffer has no stale chars", base >= 0 and text[base:base + 4] == "xy  ",
              repr(text[:12]))
        if base < 0:
            base = 0

        fb = dword(mon, GFX_INFO)
        pitch = word(mon, GFX_INFO + 4)
        check("framebuffer ready", fb == 0xFD000000 and pitch == 3200,
              "fb=0x%X pitch=%d" % (fb, pitch))

        check_cell("cell renders 'x' with no overlap",
                   cell_pixels(mon, fb, pitch, base), "x", font, results)
        check_cell("cell renders 'y' with no overlap",
                   cell_pixels(mon, fb, pitch, base + 1), "y", font, results)
        check_cell("cell after text fully clear (no bleed)",
                   cell_pixels(mon, fb, pitch, base + 2), None, font, results)

        # Dense glyphs: render 8 'W's, erase 4, render 'abcd' over them.
        for _ in range(8):
            mon.cmd("sendkey w", 0.45)
        for _ in range(4):
            mon.cmd("sendkey backspace", 0.45)
        for ch in "abcd":
            mon.cmd("sendkey " + ch, 0.45)

        buf = xp(mon, TEXT_BUF, 80, 0.3)
        text = "".join(chr(c) if 32 <= c < 127 else " " for c in buf)
        check("dense overwrite shadow clean", text[base:base + 10] == "xywwwwabcd", repr(text[:20]))
        for i, ch in enumerate("xywwwwabcd"):
            check_cell("cell %d renders '%s' after overwrite" % (base + i, ch),
                       cell_pixels(mon, fb, pitch, base + i), ch, font, results)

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

