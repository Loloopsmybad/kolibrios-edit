# Windows basic display/mouse path — REA learning notes

**Scope: learning only.** No code from Windows was copied into DemonCore.

## Target and tools

- Artifact: `C:\Windows\System32\win32u.dll`
- SHA-256: `5b6b26efe97f6ac4205d0a34e21e66f28a49f718ffa45b396a2023d14f226195`
- REA 7.2.0 + Ghidra 12.2 + Temurin JDK 25, Windows x64, read-only analysis
- Evidence bundle: `rea-win32u-evidence.json` (17 records, exported via REA)

## What the binary is

`win32u.dll` is the thin user-mode transition layer for `NtUser*`/`NtGdi*`
syscalls. It is *not* the graphics driver — it only crosses the user/kernel
boundary. The real display work lives in `win32kbase.sys`, `win32kfull.sys`
and `dxgkrnl.sys`.

REA inventory found:

- **30** cursor procedures (e.g. `NtUserSetCursorPos`, `NtUserGetCursorPos`,
  `NtUserSetCursor`, `NtUserShowCursor`, `NtUserClipCursor`)
- **27** display procedures (e.g. `NtUserChangeDisplaySettings`,
  `NtUserQueryDisplayConfig`, `NtGdiDdDDISetDisplayMode`,
  `NtGdiDdDDIGetDisplayModeList`)
- **18** mouse procedures (e.g. `NtUserInjectMouseInput`,
  `NtUserGetMouseMovePointsEx`, `NtUserSwapMouseButton`)

## Key observation: every entry point is a syscall thunk

Decompiled/assembled examples (identical 8-instruction shape):

```
NtUserSetCursorPos        syscall id 0x152C
NtUserGetCursorPos        syscall id 0x1420
NtUserChangeDisplaySettings syscall id 0x13B0
NtUserInjectMouseInput    syscall id 0x149A

MOV R10, RCX                    ; 4th argument -> R10 (Windows x64 ABI)
MOV EAX, <syscall id>           ; syscall number
TEST byte ptr [0x7FFE0308], 1   ; shared-user-data flag: SYSCALL vs INT 0x2E
JNZ  use_int2e
SYSCALL
RET
use_int2e:
INT 0x2E
RET
```

So Windows' "basic display driver" from user mode is: put the syscall ID in
EAX, forward arguments, and let the kernel do everything. There are **no BIOS
calls** anywhere in this path — modern Windows talks directly to the GPU via
its kernel drivers.

## Relevance to DemonCore

| Windows layer | DemonCore 16-bit equivalent | DemonCore 32-bit plan |
|---|---|---|
| `win32u.dll` syscall thunk | BIOS `INT 10h`/`INT 16h` calls | own syscall/trap interface (later) |
| `win32k*.sys` / `dxgkrnl.sys` | not present (BIOS does it) | native VBE framebuffer + input drivers |
| Hardware GPU driver | BIOS VBE functions | direct registers (e.g. i915) later |

The practical lesson: the *shape* of a display subsystem is "thin entry layer
+ kernel owner of hardware". Our 16-bit stage uses the BIOS as that owner;
the 32-bit stage replaces it with our own code, exactly as Windows replaces
the BIOS with `dxgkrnl.sys`.

## Limitations

- Ghidra pseudocode/assembly is decompiler-derived, not original source.
- Windows x64 on Windows is read-only in REA (no annotation writes).
- Inventory counts do not prove complete function discovery.
