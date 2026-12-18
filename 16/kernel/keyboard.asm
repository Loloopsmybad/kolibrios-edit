; ---- BIOS keyboard services (INT 16h) ----
; No custom keyboard driver is needed: the BIOS owns the keyboard controller.

key_available:
    mov ah, 0x01
    int 0x16
    ret                     ; ZF=1 -> no key waiting

read_key:
    pusha
    xor ax, ax              ; AH=0: wait for a keypress
    int 0x16
    mov [last_key], ax
    popa
    ret

wait_key:
    pusha
.wait:
    call key_available
    jnz .got
    jmp .wait
.got:
    call read_key
    popa
    ret

read_line:
    ; Reads a line into input_buf, NUL-terminated; input_len = length.
    pusha
    mov word [input_len], 0
.loop:
    xor ax, ax
    int 0x16                ; wait for next key
    cmp al, 0x0D
    je .done
    cmp al, 0x08
    je .backspace
    cmp al, 0x0C            ; Ctrl+L clears the screen
    je .clear
    cmp al, 0x20
    jb .loop                ; ignore control keys
    mov ah, 0x0E
    xor bh, bh
    int 0x10                ; echo
    mov bx, [input_len]
    cmp bx, 127
    jae .loop
    mov [input_buf + bx], al
    inc word [input_len]
    jmp .loop
.backspace:
    cmp word [input_len], 0
    je .loop
    dec word [input_len]
    mov ah, 0x0E
    xor bh, bh
    mov al, 0x08
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .loop
.clear:
    call clear_screen
    jmp .loop
.done:
    mov bx, [input_len]
    mov byte [input_buf + bx], 0
    call newline
    popa
    ret

input_buf  times 128 db 0
input_len  dw 0
last_key   dw 0
