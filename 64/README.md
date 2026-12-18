# 64-bit long mode — active stage

A minimal long-mode kernel that runs with **no BIOS calls** after the
bootloader. It prints directly to the VGA text buffer.

## What works

- Boot sector loads the kernel to 0x10000 via INT 13h extensions
- A20 enabled via the fast A20 gate (port 0x92)
- GDT: null, 32-bit code/data, long-mode code (selector 0x18, L bit set)
- 4-level PAE paging: PML4 → PDPT → PDT → PT at 0x20000, identity-mapping
  the first 2 MiB with 4 KiB pages
- CR4.PAE, CR3, EFER.LME, CR0.PE+PG
- Far return (`o32 retf`) reloads CS with the long-mode selector
- 64-bit kernel clears and prints to VGA memory, then halts

Verified in QEMU: CS = 0x18 (CS64), RIP = 0x1004C in the kernel halt loop,
EFER.LME/LMA set, no triple fault. The first banner character was read back
from VGA memory to confirm direct framebuffer writes.

## Bugs found and fixed while building

1. GDT fields written with a single `dw` list — NASM made every field a word,
   corrupting the descriptors. Fixed with explicit `db`/`dw`.
2. Page tables originally at 0xA000 — that area got clobbered; moved to
   0x20000.
3. Only three paging levels were built (PML4→PDPT→PDT). 4 KiB pages need a
   fourth level (PT). Added it.
4. `o32 jmp` far encoded incorrectly by NASM 2.07 — replaced with
   `o32 retf` (push CS, push EIP, far return).

## Build / run

```
make
make run
```
