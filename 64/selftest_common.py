r"""Shared helpers for the 64-bit automated self-tests.

Symbol addresses come from a fresh NASM listing of the 64-bit kernel so
tests keep working as the kernel changes size.  Kernel is loaded at 0x10000.
"""
import os
import re
import socket
import subprocess
import tempfile
import time

ROOT = os.path.dirname(os.path.abspath(__file__))
NASM = r"C:\Program Files (x86)\NASM\nasm.exe"
KERNEL_ASM = os.path.join(ROOT, "kernel", "kernel.asm")
GEN = os.path.join(ROOT, "kernel", "gen")
KERNEL_LOAD = 0x10000

ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
DUMP_LINE = re.compile(r"^([0-9a-fA-F]{4,}):\s+((?:0x[0-9a-fA-F]{2}\s*)+)", re.M)
SYMBOL_LINE = re.compile(r"^\s*\d+\s+([0-9A-Fa-f]{8})\s+\S+\s+<1>\s+(\w+)\s+")


def symbol_offsets():
    lst = os.path.join(tempfile.gettempdir(), "dc64_selftest.lst")
    out = os.path.join(tempfile.gettempdir(), "dc64_selftest.bin")
    subprocess.check_call([
        NASM, "-f", "bin", "-l", lst,
        "-I" + GEN + os.sep,
        "-I" + os.path.join(ROOT, "kernel") + os.sep,
        "-o", out, KERNEL_ASM,
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    names = {}
    with open(lst, "r", errors="replace") as fh:
        for line in fh:
            m = SYMBOL_LINE.match(line)
            if m:
                names[m.group(2)] = KERNEL_LOAD + int(m.group(1), 16)
    return names


class Monitor:
    def __init__(self, port, timeout=0.6):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=2)
        self.s.settimeout(timeout)
        self.drain()

    def drain(self):
        out = b""
        while True:
            try:
                chunk = self.s.recv(65536)
                if not chunk:
                    break
                out += chunk
            except socket.timeout:
                break
        return out.decode("ascii", "replace")

    def cmd(self, text, wait=0.4):
        self.s.sendall((text + "\n").encode())
        time.sleep(wait)
        return self.drain()


def xp(mon, addr, count, wait=0.5):
    raw = ANSI.sub("", mon.cmd("xp /%dbx 0x%X" % (count, addr), wait))
    vals = []
    for m in DUMP_LINE.finditer(raw):
        line_addr = int(m.group(1), 16)
        if line_addr == addr + len(vals):
            vals.extend(int(b, 16) for b in re.findall(r"0x([0-9a-fA-F]{2})", m.group(2)))
        elif line_addr == addr:
            vals = [int(b, 16) for b in re.findall(r"0x([0-9a-fA-F]{2})", m.group(2))]
    if len(vals) < count:
        raise RuntimeError("xp at 0x%X: got %d/%d bytes" % (addr, len(vals), count))
    return vals[:count]


def dword(mon, addr):
    b = xp(mon, addr, 4)
    return b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24


def word(mon, addr):
    b = xp(mon, addr, 2)
    return b[0] | b[1] << 8


def text_screen(mon, text_buf):
    buf = xp(mon, text_buf, 2000, 1.4)
    return ["".join(chr(c) if 32 <= c < 127 else " " for c in buf[i*80:(i+1)*80]).rstrip()
            for i in range(25)]


def send_keys(mon, text, wait=0.5):
    for ch in text:
        mon.cmd("sendkey " + ch, wait)
