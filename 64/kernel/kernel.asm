; DemonCore 64-bit kernel (long mode).
;
; The proven 32-bit bootloader loads us at 0x1000 in protected mode with a
; 32bpp VBE framebuffer already configured.  We switch ourselves into long
; mode at entry, then run the shared 32-bit drivers (mechanically adapted by
; build.py) with a 64-bit IDT.

bits 32
org 0x1000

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

    jmp switch_long

; ------------------------------------------------------------------
; Enter long mode from 32-bit protected mode.
; Page tables at 0x60000: PML4 -> PDPT -> PDT, 2 MiB pages.
;   PDT[0]   maps 0..2 MiB identity
;   PDT[488] maps the VBE LFB at 0xFD000000
; GDT at 0x70000: null, 32-bit code/data, 64-bit code (selector 0x18).
; ------------------------------------------------------------------
switch_long:
    ; DS/ES/SS still carry the real-mode 64 KB limit; reload them with the
    ; bootloader's flat 4 GB data descriptor before touching high memory.
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x90000

    xor eax, eax
    mov edi, 0x60000
    mov ecx, 3072
    rep stosd

    mov dword [0x60000], 0x61003
    mov dword [0x61000], 0x62003
    mov dword [0x61018], 0x62003
    mov dword [0x62000], 0x00000083
    mov dword [0x62000 + 488*8], 0xFD000083
    ; NIC MMIO window 0xFEA00000..0xFEBFFFFF (e1000 BAR at 0xFEBC0000)
    mov dword [0x62000 + 501*8], 0xFEA00083

    mov edi, 0x70000
    mov ecx, 32 / 4
    rep stosd
    mov dword [0x70008], 0x0000FFFF
    mov dword [0x7000C], 0x00CF9A00
    mov dword [0x70010], 0x0000FFFF
    mov dword [0x70014], 0x00CF9200
    mov dword [0x70018], 0x0000FFFF
    mov dword [0x7001C], 0x00AF9A00
    mov word [0x70100], 31
    mov dword [0x70102], 0x70000
    lgdt [0x70100]

    mov eax, cr4
    or  eax, 0x20
    mov cr4, eax
    mov eax, 0x60000
    mov cr3, eax
    mov ecx, 0xC0000080
    rdmsr
    or  eax, 0x100
    wrmsr
    mov eax, cr0
    or  eax, 0x80000001
    mov cr0, eax
    jmp 0x18:kernel64

align 16
kernel64:
bits 64
    jmp kernel_main

; ---- Shared drivers (from the 32-bit stage) -----------------------------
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
%include "editor.asm"
%include "gpu.asm"
%include "net.asm"
%include "syscall.asm"
%include "smp.asm"
%include "shell.asm"

kernel_main:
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
    call net_init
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
    mov [idt + ebx], ax
    mov word [idt + ebx + 2], 0x18
    mov word [idt + ebx + 4], 0x8E00
    shr eax, 16
    mov [idt + ebx + 6], ax
    mov dword [idt + ebx + 8], 0
    mov dword [idt + ebx + 12], 0
    ret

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

align 16
idt:
    times 256 * 16 db 0

align 16
idtr:
    dw 256 * 16 - 1
    dq idt
