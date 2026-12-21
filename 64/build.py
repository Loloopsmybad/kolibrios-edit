"""Assemble DemonCore into a bootable raw disk image.

The 64-bit stage reuses the 32-bit driver sources.  Those sources use
32-bit push/pop forms which are illegal in long mode, so build.py writes
mechanically adapted copies into kernel/gen/ and NASM includes those first.
"""
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
NASM = r"C:\Program Files (x86)\NASM\nasm.exe"
BUILD = os.path.join(ROOT, "build")
GEN = os.path.join(ROOT, "kernel", "gen")
SHARED = os.path.join(ROOT, "kernel", "src")   # 64-bit stage is self-contained
IMAGE = os.path.join(BUILD, "os.img")
IMAGE_SIZE = 2048 * 512  # 1 MiB minimum raw HDD image

SOURCES = [
    ("boot/boot.asm", "boot.bin"),
    ("kernel/kernel.asm", "kernel.bin"),
]

SHARED_FILES = (
    "font.asm", "display.asm", "timer.asm", "keyboard.asm", "mouse.asm",
    "desktop.asm", "pci.asm", "xhci.asm", "disk.asm", "fat32.asm",
    "explorer.asm", "video.asm", "camera.asm", "editor.asm", "gpu.asm", "net.asm",
    "syscall.asm", "shell.asm",
    "smp.asm",
)

REGS = {
    "eax": "rax", "ebx": "rbx", "ecx": "rcx", "edx": "rdx",
    "esi": "rsi", "edi": "rdi", "ebp": "rbp", "esp": "rsp",
}


def adapt(text):
    """Translate 32-bit-only idioms into long-mode-equivalent forms."""
    for r32, r64 in REGS.items():
        text = re.sub(r"\bpush\s+" + r32 + r"\b", "push " + r64, text, flags=re.I)
        text = re.sub(r"\bpop\s+" + r32 + r"\b", "pop " + r64, text, flags=re.I)
    text = re.sub(r"\bpusha\b", "pushad", text)
    text = re.sub(r"\bpopa\b", "popad", text)
    text = re.sub(r"\biretd\b", "iretq", text)
    # Long mode has no 32-bit push/pop operand size; qword is safe here
    # because push/pop pairs restore the exact bytes they read.
    text = re.sub(r"\bpush\s+dword\s+\[", "push qword [", text, flags=re.I)
    text = re.sub(r"\bpop\s+dword\s+\[", "pop qword [", text, flags=re.I)
    # Indirect call/jmp through a 32-bit register is not encodable.
    for r32, r64 in REGS.items():
        text = re.sub(r"\bcall\s+" + r32 + r"\b", "call " + r64, text, flags=re.I)
        text = re.sub(r"\bjmp\s+" + r32 + r"\b", "jmp " + r64, text, flags=re.I)
    return text


def prepare_sources():
    os.makedirs(GEN, exist_ok=True)
    for name in SHARED_FILES:
        src = os.path.join(SHARED, name)
        if not os.path.exists(src):
            continue
        with open(src, "r", encoding="utf-8", errors="replace") as handle:
            text = handle.read()
        # The 32-bit AP trampoline is protected-mode only; the 64-bit stage
        # supplies its own SMP, so stub the shared one out.
        if name == "smp.asm":
            text = ("; SMP is provided by the 64-bit stage\n"
                    "ap_running dd 0\n"
                    "ap_ticks   times 8 dd 0\n")
        with open(os.path.join(GEN, name), "w", encoding="utf-8") as handle:
            handle.write(adapt(text))


def main():
    if "--clean" in sys.argv:
        shutil.rmtree(BUILD, ignore_errors=True)
        shutil.rmtree(GEN, ignore_errors=True)
        print("cleaned", BUILD, GEN)
        return

    os.makedirs(BUILD, exist_ok=True)
    prepare_sources()
    for source, output in SOURCES:
        command = [
            NASM, "-f", "bin", "-g",
            "-I" + GEN + os.sep,
            "-I" + os.path.join(ROOT, "include") + os.sep,
            "-I" + os.path.join(ROOT, "kernel") + os.sep,
            "-o", os.path.join(BUILD, output),
            os.path.join(ROOT, source),
        ]
        subprocess.check_call(command, cwd=ROOT)

    with open(os.path.join(BUILD, "boot.bin"), "rb") as handle:
        boot = handle.read()
    with open(os.path.join(BUILD, "kernel.bin"), "rb") as handle:
        kernel = handle.read()

    if len(boot) != 512:
        raise SystemExit("boot sector must be exactly 512 bytes, got %d" % len(boot))
    if len(kernel) > 96 * 512:
        raise SystemExit("kernel exceeds 96 sectors: %d bytes" % len(kernel))

    image = bytearray(boot + kernel)
    # FAT32 demo data at LBA 300 (same layout as the 32-bit stage).
    data_path = os.path.join(BUILD, "data.img")
    if os.path.exists(data_path):
        data = open(data_path, "rb").read()[:8192 * 512]
        off = 300 * 512
        if len(image) < off + len(data):
            image.extend(b"\x00" * (off + len(data) - len(image)))
        image[off:off + len(data)] = data
    video_path = os.path.join(BUILD, "video.bin")
    if os.path.exists(video_path):
        video = open(video_path, "rb").read()
        off = 8500 * 512
        if len(image) < off + len(video):
            image.extend(b"\x00" * (off + len(video) - len(image)))
        image[off:off + len(video)] = video
    if len(image) < IMAGE_SIZE:
        image.extend(b"\x00" * (IMAGE_SIZE - len(image)))
    with open(IMAGE, "wb") as handle:
        handle.write(image)

    print("built %s (%d bytes, %d kernel bytes)" % (IMAGE, len(image), len(kernel)))


if __name__ == "__main__":
    main()
