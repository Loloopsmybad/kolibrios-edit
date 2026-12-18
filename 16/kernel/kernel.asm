; DemonCore 16-bit kernel entry point.
; Runs in real mode; all display/keyboard/disk services come from the BIOS,
; with a small direct PS/2 driver for the mouse.

bits 16
org 0x8000

jmp kernel_main

%include "constants.inc"
%include "string.asm"
%include "keyboard.asm"
%include "disk.asm"
%include "display.asm"
%include "mouse.asm"
%include "shell.asm"

kernel_main:
    ; DS, ES and SS are all 0 from the boot sector.
    call set_text_mode
    call clear_screen

    mov si, banner
    call puts
    call newline
    mov si, hint
    call puts
    call newline

    ; Collect VBE info and pick a graphics mode once at startup,
    ; so the 'vbe' and 'gfx' commands have real data to use.
    call vbe_detect
    call vbe_find_mode

    ; Install the PS/2 mouse driver (IRQ12).
    call mouse_install
    sti

    jmp shell_run

banner db "DemonCore 16-bit - BIOS shell", 0
hint   db "Type 'help' for commands.", 0
