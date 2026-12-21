"""Assemble DemonCore into a bootable raw disk image."""
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
NASM = r"C:\Program Files (x86)\NASM\nasm.exe"
BUILD = os.path.join(ROOT, "build")
IMAGE = os.path.join(BUILD, "os.img")
IMAGE_SIZE = 2053 * 512  # 1 MiB minimum raw HDD image

# Fixed guest-physical placements (LBA).
FAT_LBA = 300            # 4 MiB FAT32 demo image: LBA 300..8491
VIDEO_LBA = 8500         # raw video frames: LBA 8500..8795, clear of FAT data

SOURCES = [
    ("boot/boot.asm", "boot.bin"),
    ("kernel/kernel.asm", "kernel.bin"),
]


def place(image, lba, data):
    """Write `data` starting at `lba`, growing/padding the image as needed."""
    off = lba * 512
    end = off + len(data)
    if len(image) < end:
        image.extend(b"\x00" * (end - len(image)))
    image[off:end] = data


def main():
    if "--clean" in sys.argv:
        shutil.rmtree(BUILD, ignore_errors=True)
        print("cleaned", BUILD)
        return

    os.makedirs(BUILD, exist_ok=True)
    for source, output in SOURCES:
        command = [
            NASM, "-f", "bin", "-g",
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
    if len(kernel) > 76 * 512:
        raise SystemExit("kernel exceeds 76 sectors: %d bytes" % len(kernel))

    image = bytearray(boot + kernel)

    data_path = os.path.join(BUILD, "data.img")
    if os.path.exists(data_path):
        place(image, FAT_LBA, open(data_path, "rb").read()[:8192 * 512])

    video_path = os.path.join(BUILD, "video.bin")
    if os.path.exists(video_path):
        place(image, VIDEO_LBA, open(video_path, "rb").read())

    if len(image) < IMAGE_SIZE:
        image.extend(b"\x00" * (IMAGE_SIZE - len(image)))
    with open(IMAGE, "wb") as handle:
        handle.write(image)

    print("built %s (%d bytes, %d kernel bytes)" % (IMAGE, len(image), len(kernel)))


if __name__ == "__main__":
    main()
