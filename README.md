# DemonCore — multi-stage OS project

A from-scratch x86 OS, organised by CPU mode. Each directory is self-contained
(it has its own build scripts and image).

| Directory | Mode | Status |
|---|---|---|
| `16/` | 16-bit real mode, BIOS services | Active — BIOS display driver, shell, keyboard + PS/2 mouse |
| `32/` | 32-bit protected mode | Placeholder — native drivers, paging, GDT/IDT |
| `64/` | 64-bit long mode | Placeholder — future target |
| `legacy/` | Original DemonCore v0.4 single-file source | Archived reference only, not built |

## Run the current build

```
cd 16
make
make run          # or: .\run-qemu.ps1
```

## Learning scope

All reverse-engineering work with REA is strictly for learning.
