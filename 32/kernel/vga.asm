; Direct VGA text-mode output (no BIOS in protected mode)

vga_clear:
    pushad
    mov edx, 0
.loop:
    mov byte [0xB8000 + edx], ' '
    mov byte [0xB8000 + edx + 1], 0x1F
    add edx, 2
    cmp edx, 4000
    jb .loop
    mov dword [vga_pos], 0
    popad
    ret

vga_putc:
    ; AL = character
    pushad
    cmp al, 0x0A
    je .newline
    cmp al, 0x0D
    je .done
    mov edx, [vga_pos]
    cmp edx, 2000
    jae .done
    shl edx, 1
    mov [0xB8000 + edx], al
    mov byte [0xB8000 + edx + 1], 0x1F
    inc dword [vga_pos]
    jmp .done
.newline:
    mov eax, [vga_pos]
    xor edx, edx
    mov ecx, 80
    div ecx
    inc eax
    mul ecx
    mov [vga_pos], eax
.done:
    popad
    ret

vga_puts:
    ; ESI = NUL-terminated string
    pushad
.loop:
    lodsb
    test al, al
    jz .done
    call vga_putc
    jmp .loop
.done:
    popad
    ret

vga_pos dd 0
