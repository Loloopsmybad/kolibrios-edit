; DemonCore 32-bit kernel entry point.
; Flat physical memory, direct hardware drivers, no BIOS services.

bits 32
org 0x1000

jmp kernel_main

%include "display.asm"
%include "timer.asm"
%include "pci.asm"
%include "xhci.asm"
%include "smp.asm"
%include "keyboard.asm"
%include "mouse.asm"
%include "syscall.asm"
%include "desktop.asm"
%include "camera.asm"
%include "disk.asm"
%include "fat32.asm"
%include "explorer.asm"
%include "video.asm"
%include "shell.asm"

kernel_main:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x90000

    call display_init
    call display_clear

    mov esi, banner
    call display_puts
    mov esi, hint
    call display_puts
    mov esi, prompt
    call display_puts

    call init_scancodes
    call setup_idt
    call setup_syscall
    call remap_pic
    call timer_init
    ; call smp_start      ; disabled: AP startup still under development
    call mouse_install
    sti

    jmp shell_run

setup_idt:
    pushad

    ; IRQ0 -> INT 0x20: PIT timer
    mov eax, timer_handler
    mov [idt + 0x20*8], ax
    mov word [idt + 0x20*8 + 2], 0x08
    mov byte [idt + 0x20*8 + 4], 0
    mov byte [idt + 0x20*8 + 5], 0x8E
    mov word [idt + 0x20*8 + 6], 0

    ; IRQ1 -> INT 0x21: keyboard
    mov eax, keyboard_handler
    mov [idt + 0x21*8], ax
    mov word [idt + 0x21*8 + 2], 0x08
    mov byte [idt + 0x21*8 + 4], 0
    mov byte [idt + 0x21*8 + 5], 0x8E
    mov word [idt + 0x21*8 + 6], 0

    ; IRQ12 -> INT 0x2C: PS/2 mouse (slave PIC, base 0x28)
    mov eax, mouse_handler
    mov [idt + 0x2C*8], ax
    mov word [idt + 0x2C*8 + 2], 0x08
    mov byte [idt + 0x2C*8 + 4], 0
    mov byte [idt + 0x2C*8 + 5], 0x8E
    mov word [idt + 0x2C*8 + 6], 0

    lidt [idtr]
    popad
    ret

remap_pic:
    pushad
    mov al, 0x11
    out 0x20, al
    out 0xA0, al
    mov al, 0x20                 ; master base
    out 0x21, al
    mov al, 0x28                 ; slave base
    out 0xA1, al
    mov al, 0x04
    out 0x21, al
    mov al, 0x02
    out 0xA1, al
    mov al, 0x01
    out 0x21, al
    out 0xA1, al
    ; Unmask IRQ0 (timer), IRQ1 (keyboard), IRQ2 (cascade), slave IRQ12.
    mov al, 0xF8
    out 0x21, al
    mov al, 0xEF
    out 0xA1, al
    popad
    ret

banner  db "DemonCore 32-bit protected mode", 0x0A, 0
hint    db "Native display + keyboard + mouse drivers.", 0x0A, 0
prompt  db "DC32> ", 0

align 8
idt        times 256*8 dq 0
idtr:
    dw 256*8 - 1
    dd idt
