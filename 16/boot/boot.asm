; DemonCore fresh build - 512-byte boot sector
; Loads the kernel from LBA 1 to 0x0000:0x8000 and jumps to it.

bits 16
org 0x7C00

DISK_DRIVE     equ 0x80
KERNEL_LBA     equ 1
KERNEL_SECTORS equ 16
KERNEL_OFF     equ 0x8000
KERNEL_SEG     equ 0x0000

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    ; Prefer INT 13h extensions (AH=42h) so CHS geometry never matters.
    mov ah, 0x41
    mov bx, 0x55AA
    mov dl, DISK_DRIVE
    int 0x13
    jc .chs_fallback
    cmp bx, 0xAA55
    jne .chs_fallback

    mov word [dapa + 2], KERNEL_SECTORS
    mov word [dapa + 4], KERNEL_OFF
    mov word [dapa + 6], KERNEL_SEG
    mov dword [dapa + 8], KERNEL_LBA
    mov dword [dapa + 12], 0
    mov si, dapa
    mov ah, 0x42
    mov dl, DISK_DRIVE
    int 0x13
    jc .fail
    jmp KERNEL_SEG:KERNEL_OFF

.chs_fallback:
    ; Legacy path: 63 sectors/track, 16 heads, LBA 1 = CHS 0/0/2.
    mov ah, 0x02
    mov al, KERNEL_SECTORS
    xor ax, ax
    mov es, ax
    mov bx, KERNEL_OFF
    mov cx, 0x0002
    mov dx, 0x0000
    mov dl, DISK_DRIVE
    int 0x13
    jc .fail
    jmp KERNEL_SEG:KERNEL_OFF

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
    db 16              ; packet size
    db 0               ; reserved
    dw KERNEL_SECTORS  ; sectors to transfer
    dw KERNEL_OFF      ; destination offset
    dw KERNEL_SEG      ; destination segment
    dd KERNEL_LBA      ; LBA low
    dd 0               ; LBA high

times 510-($-$$) db 0
dw 0xAA55
