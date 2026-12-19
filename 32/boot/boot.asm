; DemonCore 32-bit bootloader (graphics stage)
; Loads kernel, copies VGA font, sets 32bpp VBE LFB mode, enters protected mode.

bits 16
org 0x0600             ; relocate here before loading a large kernel

KERNEL_LBA     equ 1
KERNEL_SECTORS equ 60
KERNEL_OFFSET  equ 0x1000

VBE_INFO  equ 0x9000
MODE_INFO equ 0x9100
GFX_INFO  equ 0x9200     ; fb dd, pitch dw, w dw, h dw, bpp db
FONT_BUF  equ 0x8000     ; 256 * 16 bytes

start:
    ; BIOS loaded us at 0x7C00. Copy ourselves to 0x0600 so the kernel
    ; (loaded at 0x1000 for 56 sectors, ending at 0x8000) cannot overwrite
    ; the code that is still executing.
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x9F00
    cld
    mov si, 0x7C00
    mov di, 0x0600
    mov cx, 256
    rep movsw
    jmp 0x0000:start_reloc

start_reloc:
    sti

    mov word [dapa + 2], KERNEL_SECTORS
    mov word [dapa + 4], KERNEL_OFFSET
    mov word [dapa + 6], 0x0000
    mov dword [dapa + 8], KERNEL_LBA
    mov dword [dapa + 12], 0
    mov si, dapa
    mov ah, 0x42
    mov dl, 0x80
    int 0x13
    jc .fail

    ; The kernel carries its own 8x8 bitmap font.

    ; VBE controller info
    mov ax, VBE_INFO
    shr ax, 4
    mov es, ax
    mov ax, VBE_INFO
    and ax, 0x0F
    mov di, ax
    mov dword [es:di], 0x32454256
    mov ax, 0x4F00
    int 0x10
    cmp ax, 0x004F
    jne .no_gfx

    mov ax, [VBE_INFO + 14]
    mov [list_off], ax
    mov ax, [VBE_INFO + 16]
    mov [list_seg], ax
.scan:
    mov ax, [list_seg]
    mov es, ax
    mov di, [list_off]
    mov cx, [es:di]
    cmp cx, 0xFFFF
    je .no_gfx
    add word [list_off], 2

    mov ax, MODE_INFO
    shr ax, 4
    mov es, ax
    mov ax, MODE_INFO
    and ax, 0x0F
    mov di, ax
    mov ax, 0x4F01
    int 0x10
    cmp ax, 0x004F
    jne .scan

    mov dx, [MODE_INFO]
    and dx, 0x0091                 ; supported + graphics + LFB
    cmp dx, 0x0091
    jne .scan
    cmp byte [MODE_INFO + 25], 32
    jne .scan
    cmp word [MODE_INFO + 18], 800
    jb .scan
    cmp word [MODE_INFO + 20], 600
    jb .scan

    mov bx, cx
    or bx, 0x4000                  ; use the linear framebuffer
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

    cli
    lgdt [gdtr]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:KERNEL_OFFSET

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
    dw KERNEL_OFFSET
    dw 0x0000
    dd KERNEL_LBA
    dd 0

list_off dw 0
list_seg dw 0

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
gdt_end:

gdtr:
    dw gdt_end - gdt_start - 1
    dd gdt_start

times 510-($-$$) db 0
dw 0xAA55
