; Minimal FAT32 root-directory reader; ATA routines live in disk.asm.

FAT_BUF   equ 0x50000
ROOT_BUF  equ 0x51000
DATA_START equ 348              ; 300 + reserved(32) + 2*FAT(16)        ; LBA of cluster 2

fat_init:
    pushad
    mov eax, 0
    mov ecx, 1
    mov edi, FAT_BUF
    call ata_read
    popad
    ret

fat_read_root:
    pushad
    mov eax, DATA_START
    mov ecx, 8
    mov edi, ROOT_BUF
    call ata_read
    popad
    ret

fat_count_entries:
    pushad
    xor ebx, ebx
    mov esi, ROOT_BUF
.loop:
    cmp byte [esi], 0
    je .done
    cmp byte [esi], 0xE5
    je .next
    inc ebx
.next:
    add esi, 32
    cmp esi, ROOT_BUF + 4096
    jb .loop
.done:
    mov [fat_count], ebx
    popad
    ret

fat_count dd 0
