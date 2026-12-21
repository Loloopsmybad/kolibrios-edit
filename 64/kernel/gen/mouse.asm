; ============================================================
; PS/2 mouse + Windows-style arrow (32-bit stage)
; IRQ12 -> IDT 0x2C. Save/restore a 14x21 rectangle.
; mouse_task is called with interrupts disabled, so the
; erase -> save -> draw sequence is atomic.
; ============================================================

mouse_install:
    pushad
    in al, 0x21                     ; mask keyboard IRQ1 while issuing commands
    or al, 0x02
    out 0x21, al

    call kbc_wait_input
    mov al, 0xAD
    out 0x64, al
    call kbc_wait_input
    mov al, 0xA7
    out 0x64, al
    call kbc_flush
    call kbc_flush

    call kbc_wait_input
    mov al, 0x20
    out 0x64, al
    call kbc_wait_output
    in al, 0x60
    or al, 0x03
    mov [kbc_config], al
    call kbc_wait_input
    mov al, 0x60
    out 0x64, al
    call kbc_wait_input
    mov al, [kbc_config]
    out 0x60, al

    call kbc_wait_input
    mov al, 0xAE                    ; re-enable keyboard
    out 0x64, al

    mov al, 0xFF
    call mouse_write
    call kbc_flush
    call kbc_wait_input
    mov al, 0xA8
    out 0x64, al
    mov al, 0xEA
    call mouse_write
    mov al, 0xF4
    call mouse_write

    mov dword [mouse_pkt_idx], 0
    mov byte [mouse_settle], 0     ; header-bit resync handles stale bytes
    mov dword [mouse_x], 200
    mov dword [mouse_y], 200
    mov byte [mouse_enabled], 1
    call mouse_save_bg
    call mouse_draw_arrow

    mov al, 0xF8                    ; restore master PIC mask (timer+keyboard)
    out 0x21, al
    popad
    ret

mouse_disable:
    pushad
    cmp byte [mouse_enabled], 0
    je .done
    call mouse_erase_arrow
    mov byte [mouse_enabled], 0
.done:
    popad
    ret

mouse_show:
    pushad
    cmp byte [mouse_enabled], 0
    jne .done
    mov byte [mouse_enabled], 1
    call mouse_save_bg
    call mouse_draw_arrow
.done:
    popad
    ret

mouse_task:
    pushad
    cmp byte [mouse_enabled], 0
    je .done
    cmp byte [mouse_moved], 0
    je .done
    call mouse_erase_arrow
    call mouse_save_bg
    call mouse_draw_arrow
    mov byte [mouse_moved], 0
.done:
    popad
    ret

kbc_wait_input:
    push rcx
    mov ecx, 0xFFFF
.loop:
    in al, 0x64
    test al, 0x02
    jz .done
    loop .loop
.done:
    pop rcx
    ret

kbc_wait_output:
    push rcx
    mov ecx, 0xFFFF
.loop:
    in al, 0x64
    test al, 0x01
    jnz .done
    loop .loop
.done:
    pop rcx
    ret

kbc_flush:
    push rcx
    mov ecx, 64
.loop:
    in al, 0x64
    test al, 0x01
    jz .done
    in al, 0x60
    loop .loop
.done:
    pop rcx
    ret

mouse_write:
    push rdx
    mov dl, al
    call kbc_wait_input
    mov al, 0xD4
    out 0x64, al
    call kbc_wait_input
    mov al, dl
    out 0x60, al
    call kbc_wait_output
    in al, 0x60                      ; ACK
    call kbc_flush                   ; drain extra reply bytes
    pop rdx
    ret

mouse_handler:
    pushad
    in al, 0x64
    test al, 0x01
    jz .eoi
    in al, 0x60

    mov ebx, [mouse_pkt_idx]
    cmp ebx, 3
    jae .eoi
    mov [mouse_pkt + ebx], al
    inc ebx
    mov [mouse_pkt_idx], ebx
    cmp ebx, 3
    jne .eoi

    cmp byte [mouse_settle], 0
    je .parse
    dec byte [mouse_settle]
    mov dword [mouse_pkt_idx], 0
    jmp .eoi
.parse:
    test byte [mouse_pkt], 0x08
    jz .resync

    mov al, [mouse_pkt]
    and al, 0x07
    mov [mouse_buttons], al

    movsx eax, byte [mouse_pkt + 1]
    add [mouse_x], eax
    movsx eax, byte [mouse_pkt + 2]
    neg eax
    add [mouse_y], eax

    movzx eax, word [sw]
    sub eax, 14
    cmp [mouse_x], eax
    jbe .xok
    mov [mouse_x], eax
.xok:
    cmp dword [mouse_x], 0
    jge .yok
    mov dword [mouse_x], 0
.yok:
    movzx eax, word [sh]
    sub eax, 21
    cmp [mouse_y], eax
    jbe .yok2
    mov [mouse_y], eax
.yok2:
    cmp dword [mouse_y], 0
    jge .moved
    mov dword [mouse_y], 0
.moved:
    mov byte [mouse_moved], 1
    mov dword [mouse_pkt_idx], 0
    jmp .eoi
.resync:
    mov dword [mouse_pkt_idx], 0
.eoi:
    mov al, 0x20
    out 0xA0, al
    out 0x20, al
    popad
    iretq

fb_addr:
    ; EAX = address of pixel (ECX=x, EDX=y)
    push rbx
    mov eax, edx
    movzx ebx, word [pitch]
    mul ebx
    push rcx
    shl ecx, 2
    add eax, ecx
    pop rcx
    add eax, [fb]
    pop rbx
    ret

mouse_save_bg:
    pushad
    mov eax, [mouse_x]
    mov [old_x], eax
    mov eax, [mouse_y]
    mov [old_y], eax
    xor ebx, ebx
.row:
    xor ebp, ebp
.col:
    mov ecx, [mouse_x]
    add ecx, ebp
    mov edx, [mouse_y]
    add edx, ebx
    call fb_addr
    mov esi, [eax]
    mov eax, ebx
    imul eax, 14
    add eax, ebp
    shl eax, 2
    mov [mouse_buf + eax], esi
    inc ebp
    cmp ebp, 14
    jb .col
    inc ebx
    cmp ebx, 21
    jb .row
    popad
    ret

mouse_erase_arrow:
    pushad
    xor ebx, ebx
.row:
    xor ebp, ebp
.col:
    mov eax, ebx
    imul eax, 14
    add eax, ebp
    shl eax, 2
    mov ecx, eax
    mov edi, [mouse_buf + ecx]
    mov ecx, [old_x]
    add ecx, ebp
    mov edx, [old_y]
    add edx, ebx
    call fb_addr
    mov [eax], edi
    inc ebp
    cmp ebp, 14
    jb .col
    inc ebx
    cmp ebx, 21
    jb .row
    popad
    ret

mouse_draw_arrow:
    pushad
    xor ebx, ebx
.blackrow:
    xor esi, esi
    mov si, [arrow_black + ebx*2]
    xor ebp, ebp
.blackcol:
    test si, 0x2000
    jz .blacknext
    mov eax, 0x00000000
    mov ecx, [mouse_x]
    add ecx, ebp
    mov edx, [mouse_y]
    add edx, ebx
    call display_putpixel
.blacknext:
    shl si, 1
    inc ebp
    cmp ebp, 14
    jb .blackcol
    inc ebx
    cmp ebx, 21
    jb .blackrow

    xor ebx, ebx
.whiterow:
    xor esi, esi
    mov si, [arrow_white + ebx*2]
    xor ebp, ebp
.whitecol:
    test si, 0x800
    jz .whitenext
    mov eax, 0x00FFFFFF
    mov ecx, [mouse_x]
    add ecx, ebp
    mov edx, [mouse_y]
    add edx, ebx
    call display_putpixel
.whitenext:
    shl si, 1
    inc ebp
    cmp ebp, 12
    jb .whitecol
    inc ebx
    cmp ebx, 19
    jb .whiterow
    popad
    ret

; ---- data ----
mouse_pkt       times 3 db 0
mouse_pkt_idx   dd 0
mouse_buttons   db 0
mouse_x         dd 200
mouse_y         dd 200
old_x           dd 200
old_y           dd 200
mouse_buf       times 14*21 dd 0
mouse_enabled   db 0
mouse_moved     db 0
mouse_settle    db 0
kbc_config      db 0

arrow_white:
    dw 0x0800, 0x0C00, 0x0A00, 0x0900, 0x0880, 0x0840
    dw 0x0820, 0x0810, 0x0808, 0x0804, 0x0802, 0x09F0
    dw 0x0C70, 0x0A30, 0x0230, 0x0230, 0x0118, 0x0118
    dw 0x00F0

arrow_black:
    dw 0x3800, 0x3C00, 0x3E00, 0x3F00, 0x3F80, 0x3FC0
    dw 0x3BE0, 0x39F0, 0x38F8, 0x387C, 0x383E, 0x3FFE
    dw 0x3FFE, 0x3FF0, 0x3FF0, 0x3EF0, 0x0FF8, 0x0FF8
    dw 0x07F8, 0x07F8, 0x03F0
