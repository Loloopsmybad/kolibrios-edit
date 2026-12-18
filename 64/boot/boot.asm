; DemonCore 64-bit stage - bootloader
; Loads the kernel, enables A20, builds GDT + PAE page tables,
; enters long mode and jumps to 64-bit code at 0x10000.

bits 16
org 0x7C00

KERNEL_LBA     equ 1
KERNEL_SECTORS equ 16
KERNEL_SEG     equ 0x1000      ; physical 0x10000

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    ; Load kernel to physical 0x10000 with INT 13h extensions.
    mov word [dapa + 2], KERNEL_SECTORS
    mov word [dapa + 4], 0x0000
    mov word [dapa + 6], KERNEL_SEG
    mov dword [dapa + 8], KERNEL_LBA
    mov dword [dapa + 12], 0
    mov si, dapa
    mov ah, 0x42
    mov dl, 0x80
    int 0x13
    jc .fail

    ; Enable A20 via the fast A20 gate.
    in al, 0x92
    or al, 0x02
    out 0x92, al

    cli

    ; Zero page tables at 0x20000..0x23FFF (PML4, PDPT, PDT, PT).
    xor eax, eax
    mov es, ax
    mov edi, 0x20000
    mov ecx, 4096
    rep stosd

    ; Four levels: PML4 -> PDPT -> PDT -> PT
    mov edi, 0x20000
    mov dword [edi], 0x21003     ; PML4[0] -> PDPT at 0x21000
    mov edi, 0x21000
    mov dword [edi], 0x22003     ; PDPT[0] -> PDT at 0x22000
    mov edi, 0x22000
    mov dword [edi], 0x23003     ; PDT[0] -> PT at 0x23000

    ; PT: 512 entries map 0..2 MiB with 4 KiB pages.
    mov edi, 0x23000
    mov eax, 0x0003
    mov ecx, 512
.map:
    mov [edi], eax
    add eax, 0x1000
    add edi, 8
    loop .map

    lgdt [gdtr]

    ; PAE + CR3
    mov eax, cr4
    or eax, 0x20
    mov cr4, eax
    mov eax, 0x20000
    mov cr3, eax

    ; EFER.LME
    mov ecx, 0xC0000080
    rdmsr
    or eax, 0x100
    wrmsr

    ; CR0.PE + CR0.PG
    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax

    ; Reload CS with the long-mode code descriptor (selector 0x18).
    ; A far return with 32-bit operand size loads EIP then CS cleanly.
    push word 0x18
    push dword 0x00010000
    o32 retf

.fail:
    mov ah, 0x0E
    mov al, 'E'
    xor bh, bh
    int 0x10
.hang:
    cli
    hlt
    jmp .hang

align 16
dapa:
    db 16, 0
    dw KERNEL_SECTORS
    dw 0x0000
    dw KERNEL_SEG
    dd KERNEL_LBA
    dd 0

; GDT at 0x8000: null, 32-bit code/data, 64-bit code (selector 0x18)
gdt_start:
    dq 0x0000000000000000

    ; 0x08 - 32-bit code
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x9A
    db 0xCF
    db 0x00

    ; 0x10 - 32-bit data
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x92
    db 0xCF
    db 0x00

    ; 0x18 - long-mode code (L bit set, D/B clear)
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x9A
    db 0xAF
    db 0x00
gdt_end:

gdtr:
    dw gdt_end - gdt_start - 1
    dd gdt_start
times 510-($-$$) db 0
dw 0xAA55
