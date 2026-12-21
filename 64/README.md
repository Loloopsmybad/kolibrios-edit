# 64-bit long mode — work in progress

The 64-bit stage reuses the 32-bit driver sources. `build.py` writes
long-mode-adapted copies into `kernel/gen/` (32-bit `push`/`pop` forms are
translated to 64-bit; `iretd` becomes `iretq`) and NASM includes those first.

## Verified working

- Boot sector self-relocates off `0x7C00` (KolibriOS does this too — BIOS
  video calls clobber that area).
- Kernel loaded to `0x10000` (`INT 13h` extensions, 96 sectors).
- VBE 32bpp LFB mode selected by the bootloader; `GFX_INFO` at `0xE600`
  reports `fb=0xFD000000`.
- Long-mode entry uses the staged sequence
  `PE -> far jump to compat code -> PG -> far return to 64-bit code`.
  Setting PE and PG together while CS still had the real-mode base caused a
  triple fault (the next instruction fetch was unmapped).
- Page tables at `0x60000`: PML4 + PDPT + one PDT, identity-mapping the first
  2 MiB with a 2 MiB page, plus 2 MiB windows for the VBE LFB
  (`0xFD000083`) and the top of memory.
- 64-bit IDT with 16-byte gates built at runtime in `setup_idt64`.

## Not yet working

The kernel reaches long mode and VBE is configured, but the display drivers
are not yet producing a verified desktop/shell on the framebuffer. The
`selftest64.py` harness currently reports no rendered banner or prompt.

## Build / run

```
py build.py
py selftest64.py
```

## Research notes

KolibriOS sources under `D:\samsung\research\kolibrios-src` were studied with
REA (the shipped `KERNEL.MNT` was opened and its strings inventoried). Useful
findings: `org $+KERNEL_BASE` re-basing at include boundaries, mapping LAPIC
MMIO as uncacheable, and the AP INIT/SIPI sequence in `kernel/trunk/core/apic.inc`.
