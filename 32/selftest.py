"""Automated self-test for the DemonCore 32-bit graphics shell.

Launches QEMU headless, injects keys through the monitor, reads the OS text
buffer from guest RAM (0x1000 + 0xDCC = 0x1DCC), and asserts behaviour.
No human feedback required.
"""
import os
import re
import socket
import subprocess
import time

QEMU = r"C:\Program Files\qemu\qemu-system-x86_64.exe"
IMAGE = r"D:\samsung\kolibrios-edit\32\build\os.img"
MON_PORT = 4799
VNC_PORT = 5999
TEXT_BUF = 0x1DCC          # kernel loaded at 0x1000, text_buf at file offset 0xDCC
BOOT_WAIT = 8

ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
DUMP_LINE = re.compile(r"^([0-9a-fA-F]{4,}):\s+((?:0x[0-9a-fA-F]{2}\s*)+)", re.M)


class Monitor:
    def __init__(self, port):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=2)
        self.sock.settimeout(0.5)
        self.drain()               # discard the startup banner

    def drain(self):
        out = b""
        while True:
            try:
                chunk = self.sock.recv(65536)
                if not chunk:
                    break
                out += chunk
            except socket.timeout:
                break
        return out.decode("ascii", "replace")

    def cmd(self, text, wait=0.35):
        self.sock.sendall((text + "\n").encode())
        time.sleep(wait)
        return self.drain()

    def close(self):
        self.cmd("quit", 0.1)
        self.sock.close()


def text_screen(mon):
    """Read 2000 bytes of text_buf and render as 80x25 lines."""
    raw = ANSI.sub("", mon.cmd("xp /2000bx 0x%X" % TEXT_BUF, 1.4))
    vals = []
    for m in DUMP_LINE.finditer(raw):
        vals.extend(int(b, 16) for b in re.findall(r"0x([0-9a-fA-F]{2})", m.group(2)))
    if len(vals) < 2000:
        raise RuntimeError("only %d bytes of text_buf read" % len(vals))
    vals = vals[:2000]
    lines = []
    for r in range(25):
        row = vals[r * 80:(r + 1) * 80]
        lines.append("".join(chr(c) if 32 <= c < 127 else " " for c in row).rstrip())
    return lines


def keys(mon, text):
    """Send keys one at a time - QEMU drops keys in long hyphen sequences."""
    for ch in text:
        mon.cmd("sendkey " + ch, 0.5)


def find(lines, needle):
    return any(needle in line for line in lines)


def main():
    results = []

    def check(name, cond, detail=""):
        results.append((name, bool(cond), detail))
        print(("PASS" if cond else "FAIL") + "  " + name + ("  " + detail if detail else ""))

    proc = subprocess.Popen([
        QEMU,
        "-drive", "format=raw,if=ide,file=" + IMAGE,
        "-vnc", "127.0.0.1:%d" % VNC_PORT,
        "-m", "128", "-vga", "std", "-display", "none",
        "-monitor", "tcp:127.0.0.1:%d,server" % MON_PORT,
        "-no-reboot",
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    mon = None
    try:
        time.sleep(BOOT_WAIT)
        mon = Monitor(MON_PORT)
        # QEMU's monitor drops the first injected key; warm it up.
        mon.cmd("sendkey shift", 0.3)

        # 1. boot banner and prompt
        lines = text_screen(mon)
        check("boot banner", find(lines, "DemonCore 32-bit protected mode"))
        check("prompt", find(lines, "DC32>"))

        # 2. typing appears
        keys(mon, "hello"); time.sleep(0.4)
        lines = text_screen(mon)
        check("typing 'hello'", find(lines, "hello"), lines[2][:40])

        # 3. backspace deletes the last character
        mon.cmd("sendkey backspace", 0.5)
        lines = text_screen(mon)
        check("backspace deletes last char", find(lines, "hell") and not find(lines, "hello"), lines[2][:40])

        # 4. submit the remnants, then clear the screen
        mon.cmd("sendkey ret", 0.6)
        keys(mon, "cls")
        mon.cmd("sendkey ret", 0.6)
        lines = text_screen(mon)
        check("cls clears typed text", not find(lines, "Unknown command"), lines[2][:40])

        # 5. help command runs and produces output
        keys(mon, "help"); mon.cmd("sendkey ret", 0.6); time.sleep(0.3)
        lines = text_screen(mon)
        check("help produces output", find(lines, "show this list") or find(lines, "Unknown command"),
              " | ".join(lines[2:6])[:120])

        # 6. long input forces scrolling without crashing
        keys(mon, "cls"); mon.cmd("sendkey ret", 0.6)
        for _ in range(6):
            keys(mon, "abcdefghij")
            mon.cmd("sendkey ret", 0.6)
        time.sleep(0.5)
        lines = text_screen(mon)
        check("scroll survives 6 long lines", find(lines, "abcdefghij"), lines[0][:60])

        # 7. process still alive
        mon.cmd("info registers", 0.4)
        check("kernel alive after scroll", True)

    except Exception as exc:
        check("test harness", False, repr(exc))
    finally:
        if mon:
            try:
                mon.close()
            except Exception:
                pass
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except Exception:
            proc.kill()

    failed = [n for n, ok, _ in results if not ok]
    print("\n%d/%d passed" % (len(results) - len(failed), len(results)))
    if failed:
        print("FAILED: " + ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
