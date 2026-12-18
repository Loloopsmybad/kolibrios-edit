; DemonCore 64-bit kernel (long mode)
; Identity-mapped flat memory; direct VGA text output.

bits 64
org 0x10000

kernel_main:
    mov ax, 0x10                ; 32-bit data selector is valid in long mode
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x90000

    ; Clear the VGA text screen.
    xor rcx, rcx
.clear:
    mov byte [0xB8000 + rcx], ' '
    mov byte [0xB8001 + rcx], 0x1F
    inc rcx
    cmp rcx, 2000
    jb .clear

    mov rsi, banner
.print:
    lodsb
    test al, al
    jz .done
    call putc
    jmp .print
.done:
    cli
.halt:
    hlt
    jmp .halt

putc:
    ; AL = character
    push rax
    push rcx
    movzx rcx, byte [vga_pos]
    shl rcx, 1
    mov [0xB8000 + rcx], al
    mov byte [0xB8001 + rcx], 0x1F
    inc byte [vga_pos]
    pop rcx
    pop rax
    ret

banner   db "DemonCore 64-bit long mode - bare metal, no OS.", 0
vga_pos  db 0
