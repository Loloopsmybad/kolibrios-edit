; ============================================================
; PS/2 mouse driver for 16-bit real mode
;
; The BIOS has NO general mouse API. INT 33h belongs to DOS
; (MOUSE.COM/SYS), not firmware. So we talk to the 8042 controller
; directly and handle IRQ12 through the real-mode IVT.
; Works in QEMU and on real PS/2 hardware.
; ============================================================

mouse_install:
    pusha
    ; IVT entry for IRQ12 = INT 0x74 (0x74*4 = 0x1D0)
    mov word [0x01D0], mouse_irq
    mov word [0x01D2], cs

    ; Unmask IRQ12 on the slave PIC (bit 4 of 0xA1).
    in al, 0xA1
    and al, 0xEF
    out 0xA1, al

    ; Disable both devices, then flush any stale output.
    call kbc_wait_input
    mov al, 0xAD
    out 0x64, al
    call kbc_wait_input
    mov al, 0xA7
    out 0x64, al
    call kbc_flush

    ; Controller config: enable IRQ1 (keyboard) and IRQ12 (mouse).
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

    ; Re-enable the keyboard device (we disabled it above).
    call kbc_wait_input
    mov al, 0xAE
    out 0x64, al

    ; Reset the mouse, enable it, use stream mode, start reporting.
    mov al, 0xFF
    call mouse_write
    call kbc_wait_input
    mov al, 0xA8
    out 0x64, al
    mov al, 0xEA
    call mouse_write
    mov al, 0xF4
    call mouse_write

    mov word [mouse_pkt_idx], 0
    mov word [mouse_x], 320
    mov word [mouse_y], 200
    mov byte [mouse_enabled], 1
    call mouse_save_cell
    call mouse_draw
    popa
    ret

mouse_disable:
    pusha
    cmp byte [mouse_enabled], 0
    je .done
    call mouse_erase
    mov byte [mouse_enabled], 0
    ; Mask IRQ12 again.
    in al, 0xA1
    or al, 0x10
    out 0xA1, al
.done:
    popa
    ret

mouse_task:
    ; Called from the shell loop; redraws the cursor after movement.
    pusha
    cmp byte [mouse_enabled], 0
    je .done
    cmp byte [mouse_moved], 0
    je .done
    call mouse_erase
    call mouse_save_cell
    call mouse_draw
    mov byte [mouse_moved], 0
.done:
    popa
    ret

; ---- 8042 helpers ----

kbc_wait_input:
    ; Wait until the controller input buffer is empty.
    push cx
    mov cx, 0xFFFF
.loop:
    in al, 0x64
    test al, 0x02
    jz .done
    loop .loop
.done:
    pop cx
    ret

kbc_wait_output:
    ; Wait until a byte is available in the output buffer.
    push cx
    mov cx, 0xFFFF
.loop:
    in al, 0x64
    test al, 0x01
    jnz .done
    loop .loop
.done:
    pop cx
    ret

kbc_flush:
    push cx
    mov cx, 0xFFFF
.loop:
    in al, 0x64
    test al, 0x01
    jz .done
    in al, 0x60
    loop .loop
.done:
    pop cx
    ret

mouse_write:
    ; AL = command for the mouse; sends via 0xD4 and reads the ACK.
    push dx
    mov dl, al
    call kbc_wait_input
    mov al, 0xD4
    out 0x64, al
    call kbc_wait_input
    mov al, dl
    out 0x60, al
    call kbc_wait_output
    in al, 0x60             ; ACK (0xFA) or error
    ; A command can return several bytes (reset returns 0xFA 0xAA 0x00).
    ; Drain them all, otherwise the IRQ handler consumes them as motion
    ; packets and X/Y become misaligned.
.drain:
    in al, 0x64
    test al, 0x01
    jz .done
    in al, 0x60
    jmp .drain
.done:
    pop dx
    ret

; ---- IRQ12 handler ----

mouse_irq:
    push ax
    push bx
    in al, 0x64
    test al, 0x01
    jz .eoi
    in al, 0x60

    mov bx, [mouse_pkt_idx]
    cmp bx, 3
    jae .eoi
    mov [mouse_pkt + bx], al
    inc bx
    mov [mouse_pkt_idx], bx
    cmp bx, 3
    jne .eoi

    ; Standard PS/2 packets always have bit 3 set in byte 0.
    ; If it is missing, the stream is misaligned -- discard and resync.
    test byte [mouse_pkt], 0x08
    jz .resync

    ; 3-byte packet: flags, delta X, delta Y
    mov al, [mouse_pkt]
    and al, 0x07
    mov [mouse_buttons], al

    mov al, [mouse_pkt + 1]
    cbw
    add [mouse_x], ax

    mov al, [mouse_pkt + 2]
    cbw
    neg ax                 ; PS/2 Y is inverted
    add [mouse_y], ax

    call mouse_clamp
    mov byte [mouse_moved], 1
    mov word [mouse_pkt_idx], 0
    jmp .eoi
.resync:
    mov word [mouse_pkt_idx], 0
.eoi:
    mov al, 0x20
    out 0xA0, al           ; slave PIC EOI
    out 0x20, al           ; master PIC EOI
    pop bx
    pop ax
    iret

mouse_clamp:
    cmp word [mouse_x], 0
    jge .x1
    mov word [mouse_x], 0
.x1:
    cmp word [mouse_x], 639
    jle .x2
    mov word [mouse_x], 639
.x2:
    cmp word [mouse_y], 0
    jge .y1
    mov word [mouse_y], 0
.y1:
    cmp word [mouse_y], 399
    jle .y2
    mov word [mouse_y], 399
.y2:
    ret

; ---- Text-mode cursor drawing ----

mouse_cell_addr:
    ; ES:BX = VGA text address for the mouse's current cell.
    mov ax, [mouse_y]
    mov bl, 16
    div bl
    xor ah, ah
    mov [mouse_cell_y], ax
    mov ax, [mouse_x]
    mov bl, 8
    div bl
    xor ah, ah
    mov [mouse_cell_x], ax
    mov ax, [mouse_cell_y]
    mov bx, 80
    mul bx
    add ax, [mouse_cell_x]
    shl ax, 1
    mov bx, ax
    mov ax, 0xB800
    mov es, ax
    ret

mouse_save_cell:
    call mouse_cell_addr
    mov [mouse_drawn_off], bx
    mov al, [es:bx]
    mov [mouse_saved], al
    mov al, [es:bx + 1]
    mov [mouse_saved + 1], al
    ret

mouse_draw:
    call mouse_cell_addr
    mov [mouse_drawn_off], bx
    mov byte [es:bx], 0xDB
    mov byte [es:bx + 1], 0x0F
    mov byte [mouse_drawn], 1
    ret

mouse_erase:
    ; Erase at the cell where the cursor was last DRAWN, not the new position.
    cmp byte [mouse_drawn], 0
    je .done
    mov ax, 0xB800
    mov es, ax
    mov bx, [mouse_drawn_off]
    mov al, [mouse_saved]
    mov [es:bx], al
    mov al, [mouse_saved + 1]
    mov [es:bx + 1], al
    mov byte [mouse_drawn], 0
.done:
    ret

; ---- Data ----

mouse_pkt       times 3 db 0
mouse_pkt_idx   dw 0
mouse_buttons   db 0
mouse_x         dw 320
mouse_y         dw 200
mouse_cell_x    dw 0
mouse_cell_y    dw 0
mouse_saved     times 2 db 0
mouse_drawn_off dw 0
mouse_drawn     db 0
mouse_enabled   db 0
mouse_moved     db 0
kbc_config      db 0
