; ---- BIOS disk services (INT 13h extensions, AH=42h) ----

disk_read:
    ; IN:  EAX = 32-bit LBA, ES:BX = destination buffer
    ; OUT: CF = 0 on success, 1 on error
    push es
    push bx
    push si
    mov [disk_lba], eax
    mov word [disk_dapa + 2], 1
    mov word [disk_dapa + 4], bx
    mov ax, es
    mov word [disk_dapa + 6], ax
    mov eax, [disk_lba]
    mov dword [disk_dapa + 8], eax
    mov dword [disk_dapa + 12], 0
    mov si, disk_dapa
    mov ah, 0x42
    mov dl, DISK_DRIVE
    int 0x13
    pushf
    popf                    ; restore CF from INT 13h
    pop si
    pop bx
    pop es
    ret

align 16
disk_dapa:
    db 16                   ; packet size
    db 0                    ; reserved
    dw 1                    ; sectors to transfer
    dw 0                    ; destination offset
    dw 0                    ; destination segment
    dd 0                    ; LBA low
    dd 0                    ; LBA high

disk_lba dd 0
