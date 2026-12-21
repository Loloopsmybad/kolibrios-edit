; DemonCore 64-bit stage - bootloader
; Loads the kernel, sets a 32bpp VBE LFB mode, builds 4 GB page tables,
; enters long mode via the staged PE -> compat -> PG -> 64-bit sequence.

bits 16
org 0x0600

KERNEL_LBA     equ 1
KERNEL_SECTORS equ 96
KERNEL_SEG     equ 0x1000      ; physical 0x10000

MODE_INFO equ 0xE500
GFX_INFO  equ 0xE600          ; fb dd, pitch dw, w dw, h dw, bpp db
PT_BASE   equ 0x60000         ; page tables (clear of kernel + scrollback)

start:
    ; Relocate off 0x7C00: BIOS video calls clobber the boot sector area.
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    cld
    mov si, 0x7C00
    mov di, 0x0600
    mov cx, 256
    rep movsw
    jmp 0x0000:start_reloc

start_reloc:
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
    jc hang

    ; ---- VBE: find a >=800x600x32 linear framebuffer mode ----
    mov ax, 0xE400
    shr ax, 4
    mov es, ax
    mov ax, 0xE400
    and ax, 0x0F
    mov di, ax
    mov dword [es:di], 0x32454256
    mov ax, 0x4F00
    int 0x10
    cmp ax, 0x004F
    jne .no_gfx

    mov ax, [0xE400 + 14]
    mov [list_off], ax
    mov ax, [0xE400 + 16]
    mov [list_seg], ax
.scan:
    mov ax, [list_seg]
    mov es, ax
    mov di, [list_off]
    mov cx, [es:di]
    cmp cx, 0xFFFF
    je .no_gfx
    add word [list_off], 2

    mov ax, MODE_INFO >> 4
    mov es, ax
    mov ax, MODE_INFO
    and ax, 0x0F
    mov di, ax
    mov ax, 0x4F01
    int 0x10
    cmp ax, 0x004F
    jne .scan

    mov dx, [MODE_INFO]
    and dx, 0x0091
    cmp dx, 0x0091
    jne .scan
    cmp byte [MODE_INFO + 25], 32
    jne .scan
    mov bx, cx
    or bx, 0x4000
    mov ax, 0x4F02
    int 0x10
    cmp ax, 0x004F
    jne .no_gfx

    mov ax, [MODE_INFO + 40]
    mov [GFX_INFO], ax
    mov ax, [MODE_INFO + 42]
    mov [GFX_INFO + 2], ax
    mov ax, [MODE_INFO + 16]
    mov [GFX_INFO + 4], ax
    mov ax, [MODE_INFO + 18]
    mov [GFX_INFO + 6], ax
    mov ax, [MODE_INFO + 20]
    mov [GFX_INFO + 8], ax
    mov byte [GFX_INFO + 10], 32
    jmp .have_gfx
.no_gfx:
    mov byte [GFX_INFO + 10], 0
.have_gfx:
    in al, 0x92                    ; enable A20
    or al, 0x02
    out 0x92, al
    cli

    ; ---- Page tables: PML4 + PDPT + 1 PDT, 12 KiB ----
    xor eax, eax
    mov es, ax
    mov edi, PT_BASE
    mov ecx, 3072
    rep stosd
    mov edi, PT_BASE
    mov dword [edi], 0x00061003    ; PML4[0] -> PDPT at +0x1000
    mov edi, PT_BASE + 0x1000
    mov dword [edi], 0x00062003    ; PDPT[0] -> 0..1 GB
    mov dword [edi + 24], 0x00062003 ; PDPT[3] -> 3..4 GB
    mov edi, PT_BASE + 0x2000
    mov dword [edi], 0x00000083    ; 0..2 MiB identity
    mov dword [edi + 488*8], 0xFD000083 ; VBE LFB at 0xFD000000
    mov dword [edi + 511*8], 0x0FFE00083 ; top 2 MiB

    lgdt [gdtr]
    mov eax, cr4
    or eax, 0x20                   ; PAE
    mov cr4, eax
    mov eax, PT_BASE
    mov cr3, eax
    mov ecx, 0xC0000080
    rdmsr
    or eax, 0x100                  ; EFER.LME
    wrmsr
    mov eax, cr0
    or eax, 1                      ; PE only - paging comes after CS reload
    mov cr0, eax

    ; Flush the stale real-mode CS base by jumping to 32-bit compat code.
    jmp 0x08:compat_start

bits 32
compat_start:
    mov eax, cr0
    or eax, 0x80000000             ; PG
    mov cr0, eax
    push word 0x18                 ; 64-bit code selector
    push dword 0x00010000          ; kernel entry
    retf
bits 16

hang:
    cli
    hlt
    jmp hang

align 16
dapa:
    db 16, 0
    dw KERNEL_SECTORS
    dw 0x0000
    dw KERNEL_SEG
    dd KERNEL_LBA
    dd 0

list_off dw 0
list_seg dw 0

; GDT: null, 32-bit code/data, 64-bit code (selector 0x18)
gdt_start:
    dq 0x0000000000000000
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x9A
    db 0xCF
    db 0x00
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x92
    db 0xCF
    db 0x00
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 0x9A
    db 0xAF                        ; L=1, D/B=0 -> 64-bit code
    db 0x00
gdt_end:

gdtr:
    dw gdt_end - gdt_start - 1
    dd gdt_start
times 510-($-$$) db 0
dw 0xAA55
