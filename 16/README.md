# DemonCore 16-bit (real mode)

Everything here runs in 16-bit real mode and uses BIOS services only:
INT 10h (video/VBE), INT 16h (keyboard), INT 13h (disk).

The mouse is the exception: the BIOS has no general mouse API, so this
project includes a small PS/2 controller driver (ports 0x60/0x64 + IRQ12).

## Files

```
boot/boot.asm       512-byte MBR, loads kernel with INT 13h extensions
kernel/kernel.asm   entry point and main shell loop
kernel/shell.asm    command parser and command implementations
kernel/keyboard.asm BIOS keyboard + line editor
kernel/mouse.asm    PS/2 mouse driver (IRQ12)
kernel/display.asm  VBE 2.0 graphics driver (INT 10h)
kernel/disk.asm     BIOS disk read
kernel/string.asm   text/serial output helpers
include/constants.inc
```

## Build / run

```
make
make run
```

## Shell commands

`help` prints the full list in the OS itself.
