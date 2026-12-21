; DemonCore 64-bit kernel (long mode).
; Reuses the 32-bit driver modules unchanged; compatibility macros map the
; 32-bit register-save idioms onto 64-bit equivalents, and the IDT uses
; 16-byte long-mode gates.

bits 64
org 0x10000

; ---- 32-bit idiom compatibility ----------------------------------------
%macro pushad 0
    push rax
    push rcx
    push rdx
    push rbx
    push rbp
    push rsi
    push rdi
%endmacro

%macro popad 0
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    pop rdx
    pop rcx
    pop rax
%endmacro

%macro iretd 0
    iretq
%endmacro

    jmp kernel_main

; ---- Shared drivers (from the 32-bit stage) -----------------------------
; display.asm pulls in font.asm itself.
%include "display.asm"
%include "timer.asm"
%include "keyboard.asm"
%include "mouse.asm"
%include "desktop.asm"
%include "pci.asm"
%include "xhci.asm"
%include "disk.asm"
%include "fat32.asm"
%include "explorer.asm"
%include "video.asm"
%include "camera.asm"
%include "syscall.asm"
%include "smp.asm"
%include "shell.asm"

kernel_main:
    mov rax, 0x7000-21
    mov byte [rax], 'K'
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x90000

    call display_init
    call display_clear

    mov esi, banner
    call display_puts
    mov esi, hint
    call display_puts
    mov esi, prompt
    call display_puts

    call init_scancodes
    call setup_idt64
    call remap_pic
    call timer_init
    call mouse_install
    sti

    jmp shell_run

; Load the long-mode IDT and install 16-byte interrupt gates at runtime.
setup_idt64:
    pushad
    mov eax, timer_handler
    mov ebx, 0x20 * 16
    call set_gate64
    mov eax, keyboard_handler
    mov ebx, 0x21 * 16
    call set_gate64
    mov eax, mouse_handler
    mov ebx, 0x2C * 16
    call set_gate64
    mov eax, syscall_handler
    mov ebx, 0x40 * 16
    call set_gate64
    lidt [idtr]
    popad
    ret

; EAX = handler address, EBX = byte offset into IDT
set_gate64:
    mov [idt + ebx], ax             ; offset low 16
    mov word [idt + ebx + 2], 0x08  ; long-mode code selector
    mov word [idt + ebx + 4], 0x8E00 ; present, DPL0, 64-bit interrupt gate
    shr eax, 16
    mov [idt + ebx + 6], ax         ; offset high 16
    mov dword [idt + ebx + 8], 0    ; offset 63:32
    mov dword [idt + ebx + 12], 0   ; reserved
    ret

; PIC remap: master 0x20..0x27, slave 0x28..0x2F; unmask IRQ0/1/2/12.
remap_pic:
    pushad
    mov al, 0x11
    out 0x20, al
    out 0xA0, al
    mov al, 0x20
    out 0x21, al
    mov al, 0x28
    out 0xA1, al
    mov al, 0x04
    out 0x21, al
    mov al, 0x02
    out 0xA1, al
    mov al, 0x01
    out 0x21, al
    out 0xA1, al
    mov al, 0xF8
    out 0x21, al
    mov al, 0xEF
    out 0xA1, al
    popad
    ret

banner  db "DemonCore 64-bit long mode", 0x0A, 0
hint    db "Native display + keyboard + mouse drivers.", 0x0A, 0
prompt  db "DC64> ", 0

; ---- Long-mode IDT: 256 gates x 16 bytes -------------------------------
align 16
idt:
    times 256 * 16 db 0

align 16
idtr:
    dw 256 * 16 - 1
    dq idt
