; ---- String / number output helpers (BIOS teletype) ----

serial_putc:
    ; AL = character. QEMU's 16550 has no real baud delay.
    pusha
    mov dx, 0x03F8
    out dx, al
    popa
    ret

serial_nibble:
    cmp al, 10
    jb .digit
    add al, 'A' - 10
    jmp .show
.digit:
    add al, '0'
.show:
    call serial_putc
    ret

serial_hex_byte:
    pusha
    mov bl, al
    shr al, 4
    call serial_nibble
    mov al, bl
    and al, 0x0F
    call serial_nibble
    popa
    ret

serial_hexdump:
    ; DS:SI = source, CX = count
    pusha
.loop:
    lodsb
    call serial_hex_byte
    loop .loop
    popa
    ret

skip_spaces:
    cmp byte [si], ' '
    jne .done
    inc si
    jmp skip_spaces
.done:
    ret

puts:
    pusha
    cld
.put_loop:
    lodsb
    test al, al
    jz .put_done
    mov ah, 0x0E
    xor bh, bh
    int 0x10
    jmp .put_loop
.put_done:
    popa
    ret

newline:
    pusha
    mov ah, 0x0E
    xor bh, bh
    mov al, 0x0D
    int 0x10
    mov al, 0x0A
    int 0x10
    popa
    ret

put_hex_nibble:
    cmp al, 10
    jb .digit
    add al, 'A' - 10
    jmp .show
.digit:
    add al, '0'
.show:
    mov ah, 0x0E
    xor bh, bh
    int 0x10
    ret

put_hex_byte:
    pusha
    mov bl, al
    shr al, 4
    call put_hex_nibble
    mov al, bl
    and al, 0x0F
    call put_hex_nibble
    popa
    ret

put_hex16:
    pusha
    mov bx, ax
    mov al, bh
    call put_hex_byte
    mov al, bl
    call put_hex_byte
    popa
    ret

dump_bytes:
    ; DS:SI = source, CX = byte count
    pusha
.dump_loop:
    lodsb
    call put_hex_byte
    loop .dump_loop
    popa
    ret
