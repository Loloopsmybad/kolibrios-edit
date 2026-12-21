; ============================================================
; KolibriOS-style system call interface for DemonCore 32-bit.
; Function number in EAX, invoked with INT 0x40. All registers
; except EAX (return value) are preserved.
;
; Ported subset (semantics from KolibriOS Docs/SysFuncs.txt):
;   1  put pixel        EBX=x, ECX=y, EDX=0x00RRGGBB
;   2  get key          EAX=1 if empty, else AH=ASCII, AL=0
;   4  draw text        EBX=X*65536+Y, ECX=colour, EDX=string
;   5  delay            EBX=hundredths of a second
;   13 draw rectangle   EBX=x*65536+w, ECX=y*65536+h, EDX=colour
;   14 screen size      EAX=(width-1)*65536+(height-1)
;   37 mouse            EBX=0 -> EAX=x*65536+y; EBX=2 -> buttons
; ============================================================

setup_syscall:
    pushad
    mov eax, syscall_handler
    mov [idt + 0x40*8], ax
    mov word [idt + 0x40*8 + 2], 0x08
    mov byte [idt + 0x40*8 + 4], 0
    mov byte [idt + 0x40*8 + 5], 0x8E
    mov word [idt + 0x40*8 + 6], 0
    popad
    ret

syscall_handler:
    pushad
    cmp eax, 1
    je .putpixel
    cmp eax, 2
    je .getkey
    cmp eax, 4
    je .drawtext
    cmp eax, 5
    je .delay
    cmp eax, 13
    je .drawrect
    cmp eax, 14
    je .screensize
    cmp eax, 37
    je .mouse
    mov dword [sys_ret], 0xFFFFFFFF
    jmp .store

.putpixel:
    mov [sys_x], ebx
    mov [sys_y], ecx
    mov eax, edx
    mov ecx, [sys_x]
    mov edx, [sys_y]
    call display_putpixel
    mov dword [sys_ret], 0
    jmp .store

.getkey:
    call key_available
    jz .no_key
    call key_get
    movzx eax, al
    shl eax, 8
    jmp .key_done
.no_key:
    mov eax, 1
.key_done:
    mov [sys_ret], eax
    jmp .store

.drawtext:
    mov eax, ebx
    shr eax, 16
    mov [sys_x], eax
    mov eax, ebx
    and eax, 0xFFFF
    mov [sys_y], eax
    mov eax, ecx
    and eax, 0x00FFFFFF
    push qword [fg]
    mov [fg], eax
    mov esi, edx
.text_loop:
    lodsb
    test al, al
    jz .text_done
    mov ecx, [sys_x]
    mov edx, [sys_y]
    call display_glyph
    add dword [sys_x], 8
    jmp .text_loop
.text_done:
    pop qword [fg]
    mov dword [sys_ret], 0
    jmp .store

.delay:
    mov ecx, ebx
.delay_outer:
    test ecx, ecx
    jz .delay_done
    dec ecx
    in al, 0x40
    mov ah, al
.delay_inner:
    in al, 0x40
    cmp al, ah
    je .delay_inner
    jmp .delay_outer
.delay_done:
    mov dword [sys_ret], 0
    jmp .store

.drawrect:
    mov eax, ebx
    shr eax, 16
    mov [sys_x], eax
    mov eax, ebx
    and eax, 0xFFFF
    mov [sys_w], eax
    mov eax, ecx
    shr eax, 16
    mov [sys_y], eax
    mov eax, ecx
    and eax, 0xFFFF
    mov [sys_h], eax
    mov [sys_color], edx
    xor ebp, ebp
.rect_row:
    xor esi, esi
.rect_col:
    mov eax, [sys_color]
    mov ecx, [sys_x]
    add ecx, esi
    mov edx, [sys_y]
    add edx, ebp
    call display_putpixel
    inc esi
    mov eax, [sys_w]
    cmp esi, eax
    jb .rect_col
    inc ebp
    mov eax, [sys_h]
    cmp ebp, eax
    jb .rect_row
    mov dword [sys_ret], 0
    jmp .store

.screensize:
    movzx eax, word [sw]
    dec eax
    shl eax, 16
    movzx edx, word [sh]
    dec edx
    or eax, edx
    mov [sys_ret], eax
    jmp .store

.mouse:
    cmp ebx, 0
    jne .mouse_buttons
    mov eax, [mouse_x]
    shl eax, 16
    mov edx, [mouse_y]
    or eax, edx
    mov [sys_ret], eax
    jmp .store
.mouse_buttons:
    movzx eax, byte [mouse_buttons]
    mov [sys_ret], eax
    jmp .store

.store:
    popad
    mov eax, [sys_ret]
    iretq

sys_ret    dd 0
sys_x      dd 0
sys_y      dd 0
sys_w      dd 0
sys_h      dd 0
sys_color  dd 0
