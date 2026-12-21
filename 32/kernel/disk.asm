; ATA PIO LBA28 read on primary master. One sector = 512 bytes.

ATA_PRIMARY equ 0x1F0

ata_wait_bsy:
    push edx
    mov edx, ATA_PRIMARY + 7
.wait:
    in al, dx
    test al, 0x80
    jnz .wait
    pop edx
    ret

; EAX = LBA, ECX = sector count, EDI = destination
ata_read:
    pushad
    cld
    mov [ata_lba], eax
    mov [ata_count], ecx
    mov [ata_dest], edi
    call ata_wait_bsy
    mov eax, [ata_lba]
    mov dx, ATA_PRIMARY + 3          ; LBA low
    out dx, al
    shr eax, 8
    mov dx, ATA_PRIMARY + 4          ; LBA mid
    out dx, al
    shr eax, 8
    mov dx, ATA_PRIMARY + 5          ; LBA high
    out dx, al
    shr eax, 8
    or al, 0xE0                      ; LBA + drive 0
    mov dx, ATA_PRIMARY + 6
    out dx, al
    mov dx, ATA_PRIMARY + 2
    mov eax, [ata_count]
    out dx, al
    mov dx, ATA_PRIMARY + 7
    mov al, 0x20
    out dx, al
    mov ecx, 0x1000
.delay:
    loop .delay
.rsector:
    call ata_wait_bsy
    mov dx, ATA_PRIMARY + 7
.rpoll:
    in al, dx
    test al, 0x08
    jnz .have_drq
    jmp .rpoll
.have_drq:
    mov edi, [ata_dest]
    mov dx, ATA_PRIMARY
    mov ecx, 256
    rep insw
    add dword [ata_dest], 512
    dec dword [ata_count]
    jnz .rsector
    popad
    ret

ata_lba   dd 0
ata_count dd 0
ata_dest  dd 0
