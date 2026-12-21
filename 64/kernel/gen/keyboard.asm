; Native PS/2 keyboard driver (IRQ1 / vector 0x21 after PIC remap)

init_scancodes:
    pushad
    mov esi, scancode_map
.loop:
    lodsb
    cmp al, 0xFF
    je .done
    movzx ebx, al
    lodsb
    mov [scancode_table + ebx], al
    jmp .loop
.done:
    popad
    ret

keyboard_handler:
    pushad
    in al, 0x60
    mov [last_scancode], al
    cmp byte [key_e0], 0
    jne .extended
    cmp al, 0xE0                 ; extended-key prefix
    jne .normal
    mov byte [key_e0], 1
    jmp .eoi
.extended:
    mov byte [key_e0], 0
    cmp al, 0x49                 ; Page Up
    je .pageup
    cmp al, 0x51                 ; Page Down
    je .pagedown
    xor al, al                   ; ignore other extended keys
    jmp .mapped
.pageup:
    mov al, 0x11
    jmp .mapped
.pagedown:
    mov al, 0x12
    jmp .mapped
.normal:
    cmp al, 0x80                 ; key-release codes
    jae .eoi
    movzx eax, al
    mov al, [scancode_table + eax]
.mapped:
    test al, al
    jz .eoi
    ; 256-byte ring buffer: counters grow forever, index wraps.
    mov ebx, [key_pos]
    sub ebx, [key_read_pos]
    cmp ebx, 256
    jae .eoi                       ; full: drop key
    mov ebx, [key_pos]
    and ebx, 255
    mov [key_buffer + ebx], al
    inc dword [key_pos]
.eoi:
    mov al, 0x20
    out 0x20, al
    popad
    iretq

; Scancode-set 1 map pairs: scancode, ASCII; 0xFF terminates.
scancode_map:
    db 0x01,0x1B                   ; Escape
    db 0x02,'1', 0x03,'2', 0x04,'3', 0x05,'4', 0x06,'5'
    db 0x07,'6', 0x08,'7', 0x09,'8', 0x0A,'9', 0x0B,'0'
    db 0x0C,'-', 0x0D,'=', 0x0E,0x08, 0x0F,9
    db 0x10,'q', 0x11,'w', 0x12,'e', 0x13,'r', 0x14,'t'
    db 0x15,'y', 0x16,'u', 0x17,'i', 0x18,'o', 0x19,'p'
    db 0x1A,'[', 0x1B,']'
    db 0x1E,'a', 0x1F,'s', 0x20,'d', 0x21,'f', 0x22,'g'
    db 0x23,'h', 0x24,'j', 0x25,'k', 0x26,'l'
    db 0x27,';', 0x28,0x27
    db 0x2C,'z', 0x2D,'x', 0x2E,'c', 0x2F,'v', 0x30,'b'
    db 0x31,'n', 0x32,'m'
    db 0x33,',', 0x34,'.', 0x35,'/'
    db 0x39,0x20
    db 0x1C,0x0D
    db 0xFF

; ---- Buffer access used by the shell ----

key_available:
    ; ZF=1 -> no key waiting
    mov eax, [key_pos]
    cmp eax, [key_read_pos]
    ret

key_get:
    ; AL = next buffered key
    mov ebx, [key_read_pos]
    and ebx, 255
    mov al, [key_buffer + ebx]
    inc dword [key_read_pos]
    ret

scancode_table times 128 db 0
last_scancode  db 0
key_e0         db 0
key_buffer     times 256 db 0
key_pos        dd 0
key_read_pos   dd 0
