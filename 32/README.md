# 32-bit protected mode — active stage

A protected-mode OS with **our own drivers** — no BIOS services after the
bootloader. The shell runs in a VBE graphics mode using our software
display driver.

## What works

- Bootloader: INT 13h LBA read, GDT, VBE mode set (800x600 32bpp LFB),
  protected-mode entry
- `kernel/display.asm` — our own VBE LFB graphics driver: putpixel,
  glyph rendering with the embedded 8x16 VGA font, text cursor, automatic
  scrolling, 256-line scrollback, hline/vline/rect, colour palette
- `kernel/keyboard.asm` — native PS/2 keyboard via IRQ1 (IDT 0x21),
  scancode map, buffered line input, Backspace erases the cell
- `kernel/mouse.asm` — native PS/2 mouse via IRQ12 (IDT 0x2C), packet sync,
  12x19 pixel arrow with exact save/restore (no trail)
- PIC remapped (master 0x20, slave 0x28)
- `kernel/shell.asm` — line editor + command table; fresh prompt after each
  command
- `kernel/syscall.asm` — KolibriOS-style `INT 0x40` syscall layer ported onto
  our drivers: fn 1 put pixel, 2 get key, 4 draw text, 5 delay, 13 draw rect,
  14 screen size, 37 mouse. Function number in EAX, EAX returns the result,
  all other registers preserved. `sysdemo` command exercises it.
- `kernel/desktop.asm` — graphical desktop mode: wallpaper with stripes, top
  panel, taskbar, four icons, and a window with a title bar. Click icons with
  the mouse, `1`/`2`/`3` switch windows, `4` opens the Camera app, `q` returns
  to the shell.
- `kernel/camera.asm` — Camera desktop app: live animated video feed with a
  software source (`camera_source_frame`), RUN/RES/BRT+/SNAP settings via
  buttons or keys (`o`,`r`,`=`/`-`,`p`), and `q` back to desktop. A real USB
  UVC capture driver can replace the source function later.
- `kernel/timer.asm` — PIT IRQ0 at ~100 Hz drives GUI animation and wakes the
  shell from `HLT`.
- `kernel/pci.asm`, `kernel/xhci.asm` — real USB driver work toward the camera:
  PCI enumeration, xHCI BAR assignment/enable/reset/run, command and event
  rings, Enable Slot (`usbslot`) and Address Device (`usbaddr`) all verified.
  `usbdev` (GET_DESCRIPTOR control transfer) is **not yet working** — the
  camera pipeline is incomplete and the CAM app still uses a software source.

## Scrolling / scrollback

When output reaches the bottom of the 80x25 text screen, the screen scrolls
up by one line and the line that scrolls off is saved into a 256-line ring
buffer at physical `0x20000` (ordinary RAM — `0xB0000` is unmapped once
VBE LFB mode is active).

- **Page Up** / **Page Down** browse the saved history. A `SCROLL` label
  appears in the top-right corner while browsing.
- Any other key returns to the live screen immediately.
- The mouse arrow is hidden while browsing and restored on return.
- The bootloader is copied from `0x7C00` to `0x0600` before loading the
  56-sector kernel, so the kernel cannot overwrite code that is still
  executing.

## Shell commands

`help`, `clear`/`cls`, `echo <text>`, `ver`, `cpu`, `color XX`,
`mouse on|off`, `pos`, `key`, `box`, `sysdemo`, `desktop`, `reboot`, `halt`/`exit`.
In the desktop: click the CAM icon (or press `4`) to open the Camera app.
`Page Up` / `Page Down` scroll through previous output.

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

This runs nine suites (76 checks total). The full run takes several
minutes; each `32\selftest_*.py` can also be run on its own.

- `32\selftest.py` - boot banner, prompt, typing, Backspace, `cls`, `help`,
  scrolling and kernel liveness (8 checks).
- `32\selftest_mouse.py` - VBE framebuffer info, initial cursor position,
  arrow rendering, X/Y movement, no cursor trail and screen-edge clamping
  (8 checks).
- `32\selftest_overlap.py` - renders `xy`, backspaces over earlier glyphs,
  then compares **every pixel** of each 8x16 cell against the embedded font
  bitmap, including a dense overwrite sequence (16 checks). This catches
  stale/overlapping glyphs that are invisible in a text-buffer dump.
- `32\selftest_scroll.py` - fills the screen past 25 lines, verifies the
  scrolled-off lines were saved, and checks that PageUp/PageDown show the
  exact history window and that typing returns to the live screen (12 checks).
- `32\selftest_keyring.py` - sends 270 keys to prove the keyboard ring buffer
  keeps working past its 256-byte size, then runs a command (4 checks).
- `32\selftest_scroll_edge.py` - proves scrolling starts exactly when the
  80x25 grid fills: no scroll at 24 lines, one scroll at the 25th, cursor on
  the bottom row (6 checks).
- `32\selftest_syscall.py` - runs `sysdemo` and verifies `INT 0x40` functions
  14 (screen size) and 1 (put pixel) through their visible effects (4 checks).
- `32\selftest_desktop.py` - enters `desktop` mode and checks wallpaper, panel,
  icon and window pixels, then verifies `q` restores the shell (9 checks).
- `32\selftest_camera.py` - opens the Camera app, verifies the feed changes over
  time, brightness/pause settings work, and `q` returns to desktop (9 checks).

Every suite must report all checks passed and the runner must exit 0.
`32\selftest_common.py` strips QEMU's echoed command text and ANSI escapes
before parsing `xp` dumps, re-reads a dump if its addresses do not follow
the expected sequence, and derives all guest-RAM symbol addresses from a
fresh NASM listing. A symbol at listing offset `0xNNN` has physical
address `0x1000 + 0xNNN` because the kernel is loaded at `0x1000`, so the
tests keep working when the kernel grows or shrinks.

Note for changes to the display driver: the cell-clear routine must reset
its X counter on every new row. Without `mov eax,[r_x0] / mov [r_x],eax`
in the row loop it clears a diagonal staircase instead of an 8x16 cell,
leaving old glyph pixels behind (visible as overlapping text).

Other bugs caught by these tests:
- Newline must check for the bottom row; otherwise `text_row` grows past
  `text_buf` and corrupts kernel memory (QEMU crash after ~25 short lines).
- The keyboard buffer is a 256-byte **ring** — monotonic `key_pos`/
  `key_read_pos` counters with `and 255` for the index. Previously the
  handler stopped accepting keys after 256 of them.
- `0xB0000` is unmapped once VBE LFB mode is active, so the scrollback ring
  lives at `0x20000` in ordinary RAM.

## Build / run

```
make
make run
```
