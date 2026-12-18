# DemonCore - fresh BIOS-based build (Windows / GnuWin32 make)
ASM     = "C:\Program Files (x86)\NASM\nasm.exe"
PYTHON  = py
QEMU    = "C:\Program Files\qemu\qemu-system-x86_64.exe"

SOURCES = $(wildcard boot/*.asm kernel/*.asm include/*.inc) build.py
IMG     = build/os.img

.PHONY: all run clean

all: $(IMG)

$(IMG): $(SOURCES)
	$(PYTHON) build.py

run: $(IMG)
	$(QEMU) -drive format=raw,if=ide,file=$(IMG) -m 128 -vga std

clean:
	$(PYTHON) build.py --clean
