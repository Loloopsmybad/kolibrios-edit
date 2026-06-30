# DemonCore - Bare Metal OS Makefile
# Build: nasm flat binary -> VDI for VirtualBox

ASM = "C:\Program Files (x86)\NASM\nasm.exe"
ASMFLAGS = -f bin -g
QEMUIMG = "C:\Program Files\qemu\qemu-img.exe"
FSUTIL = fsutil

SRC = src/boot.s
BUILD = build
OUT = $(BUILD)/os-image
VDI = $(BUILD)/demoncore-bios.vdi

all: $(VDI)

$(BUILD):
	mkdir $(BUILD)

$(OUT): $(SRC) | $(BUILD)
	$(ASM) $(ASMFLAGS) -o $@ $<
	$(FSUTIL) file createnew $(BUILD)/os-image.pad 515585
	copy /b $(BUILD)/os-image + $(BUILD)/os-image.pad $(BUILD)/os-image.padded
	del $(BUILD)/os-image.pad
	move /y $(BUILD)/os-image.padded $@

$(VDI): $(OUT)
	$(QEMUIMG) convert -O vdi $< $@

clean:
	del /Q $(BUILD)/os-image $(BUILD)/*.vdi $(BUILD)/*.pad $(BUILD)/*.padded 2>nul

rebuild: clean all
