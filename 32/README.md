# 32-bit protected mode — active stage

A protected-mode OS with **our own drivers** — no BIOS services after the
bootloader. The shell runs in a VBE graphics mode using our software
display driver.

## What works

- Bootloader: INT 13h LBA read, GDT, VBE mode set (800x600 32bpp LFB),
  protected-mode entry
- `kernel/display.asm` — our own VBE LFB graphics driver: putpixel,
  glyph rendering with the embedded 8x16 VGA font, text cursor, scrolling,
  hline/vline/rect, colour palette
- `kernel/keyboard.asm` — native PS/2 keyboard via IRQ1 (IDT 0x21),
  scancode map, buffered line input, Backspace erases the cell
- `kernel/mouse.asm` — native PS/2 mouse via IRQ12 (IDT 0x2C), packet sync,
  12x19 pixel arrow with exact save/restore (no trail)
- PIC remapped (master 0x20, slave 0x28)
- `kernel/shell.asm` — line editor + command table

## Shell commands

`help`, `clear`/`cls`, `echo <text>`, `ver`, `cpu`, `color XX`,
`mouse on|off`, `pos`, `key`, `box`, `reboot`, `halt`/`exit`.

## Important bug fixed

The framebuffer address was computed as `(y*pitch + x)*4`; correct is
`y*pitch + x*4` (pitch is already in bytes). The old formula multiplied
Y by 4, causing vertically stretched text and putting the mouse cursor
off-screen. Both the display driver and mouse driver had this bug.

## Research

- `docs/research/windows-display-mouse-rea.md` — REA analysis of win32u.dll
- `docs/research/windows-text-rendering-rea.md` — REA analysis of DWrite.dll;
  explains why Windows setup renders smooth text with no GPU driver
  (firmware framebuffer + professional rasteriser), same architecture as us.

## Automated self-tests (no human feedback needed)

The 32-bit stage is verified entirely from the guest's RAM and framebuffer.
QEMU is launched headless; keys and mouse motion are injected through the
QEMU monitor; the OS text shadow buffer and mouse variables are read back
with the monitor `xp` command. Nothing depends on screenshots or manual
inspection.

```
py 32\selftest_all.py
```

This runs two suites:

- `32\selftest.py` - boot banner, prompt, typing, Backspace, `cls`, `help`,
  scrolling and kernel liveness (8 checks).
- `32\selftest_mouse.py` - VBE framebuffer info, initial cursor position,
  arrow rendering, X/Y movement, no cursor trail and screen-edge clamping
  (8 checks).

Both must report `8/8 passed`. The harness strips QEMU's echoed command
text and ANSI escape sequences before parsing `xp` dumps, and uses a
warm-up key plus ~500 ms between injected keys because QEMU drops the
first key of a fresh monitor connection.

Guest-RAM addresses used by the harness come from the NASM listing
(`nasm -f bin -l ... kernel.asm`): a symbol at listing offset `0xNNN`
has physical address `0x1000 + 0xNNN` because the kernel is loaded at
`0x1000`.

## Build / run

```
make
make run
```
