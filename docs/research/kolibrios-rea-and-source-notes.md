# KolibriOS display/input research (REA + shipped sources)

## Artifacts examined

- `kolibrios-0.7.7.0-9280-g11b7b6f6-en_US.iso` from `kolibrios.org/en/download`
- ISO contains `kolibri.img` (1.4 MB boot floppy); `KERNEL.MNT` inside it is
  the 108,742-byte kernel binary.
- SHA-256 of `KERNEL.MNT`: `5e814e59cdfcc165711dd85e42d06d6f8eb56f5b293c21dbe1af9f43de1785b6`
- Sources cloned from `https://git.kolibrios.org/KolibriOS/kolibrios` for
  reading algorithms. BareMetal OS repos were reference only (64-bit, text
  mode + hardware cursor), not a port target.

## Bitness

KolibriOS is **32-bit x86 protected mode** (i586+). The kernel's own strings
include `Fatal - CPU 386+ required.` and `KolibriOS v0.7.7.0`. This matches
our active DemonCore 32-bit stage, so its display/mouse behaviour is directly
comparable.

## REA methodology and limitations

- REA's Windows Ghidra provider does not admit a headerless raw x86 binary.
  `open_binary` with `format=raw-binary, architecture=x86, entry_point=0x100000`
  opened, but `binary_overview` reported `target_unsupported`.
- Workaround: wrap `KERNEL.MNT` in a minimal PE32 (`kernel_wrapped.exe`, one
  `.text` section at RVA `0x1000`, entry `0x1000`, image base `0x400000`).
  Ghidra then analysed the same bytes as x86 code.
- Auto-analysis recovered only 2 procedures and 37 typed strings (offline
  scanning found 106 printable runs). The kernel is hand-written FASM with
  non-standard calling conventions, so Ghidra's function discovery is weak.
  REA is useful here for confirming format/bitness and for string/xref work;
  the FASM sources and `Docs/SysFuncs.txt` supply the semantics.
- No code was copied. Findings are used only to validate and improve our own
  drivers.

## Relevant KolibriOS design points

From `kernel/trunk/video/framebuffer.inc`, `boot/bootvesa.inc`,
`gui/mouse.inc`, `hid/mousedrv.inc`, `kernel/trunk/gui/font.inc`:

1. **Firmware sets the mode, OS draws the pixels.** Boot code calls VBE, then
   the kernel stores LFB address, width, height, bpp and (importantly) the
   real `BytesPerScanLine`. A comment explicitly notes that pitch is not
   always `width * bpp / 8`. Our `GFX_INFO` does the same and our pixel address
   `fb + y*pitch + x*4` is correct for the same reason.
2. **Per-bpp pixel-function dispatch.** KolibriOS assigns `PUTPIXEL`/`GETPIXEL`
   function pointers for 16/24/32 bpp and installs `check_mouse` hooks so
   drawing under the cursor is intercepted. We are 32bpp-only and use
   erase/save/redraw instead — functionally equivalent, much simpler.
3. **Paging / write-combining.** KolibriOS maps the LFB with PAT write-combining
   for speed. We run with flat physical memory and uncached writes; adequate
   at 800x600 and keeps the driver tiny.
4. **Font.** KolibriOS uses a 6x12 font and computes screen cols/rows from
   resolution and font metrics. Our embedded 8x16 font gives a fixed 80x25
   grid at 800x600.
5. **Cursor.** KolibriOS keeps multiple cursor images and does per-window
   cursor switching; the visible arrow is drawn from masks with the covered
   pixels restored. Our 14x21 arrow uses exact save/restore of the covered
   rectangle, which already passes a pixel-level no-trail test.
6. **Scrolling.** KolibriOS scrolls by copying rows up in the framebuffer and
   in its screen buffer; scrolled-off lines are discarded. Our 256-line
   scrollback ring (in unused VGA text VRAM at `0xB0000`) retains them and
   exposes them through PageUp/PageDown.

## Conclusion for DemonCore

Our architecture is the same as KolibriOS at the level that matters: BIOS/VBE
sets up a linear framebuffer and our own software renderer writes pixels to
it. The REA exercise confirmed we are not missing a hardware path, and the
source review confirmed our pitch handling and cursor strategy are sound.
The features we added beyond it (automated pixel-level self-tests, scrollback,
keyboard E0 extended-key handling) are our own work.
