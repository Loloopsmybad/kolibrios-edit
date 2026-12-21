; ============================================================
; DemonCore 32-bit graphics display driver (VBE LFB, 32bpp)
; Own code. Text shadow buffer preserves command output when the
; mouse cursor forces a full repaint.
; ============================================================

GFX_INFO equ 0xE600
CHAR_W   equ 8
CHAR_H   equ 16
TEXT_COLS equ 80
TEXT_ROWS equ 25
SB_BASE  equ 0x20000     ; ordinary RAM (VGA 0xB0000 is unmapped in LFB mode)
SB_LINES equ 256
VIEW_BUF equ 0x25000     ; 80x25 snapshot of the visible scrollback window

display_init:
    pushad
    mov eax, [GFX_INFO]
    mov [fb], eax
    mov ax, [GFX_INFO + 4]
    mov [pitch], ax
    mov ax, [GFX_INFO + 6]
    mov [sw], ax
    mov ax, [GFX_INFO + 8]
    mov [sh], ax
    mov dword [fg], 0x00FFFFFF
    mov dword [bg], 0x00000030
    mov dword [text_col], 0
    mov dword [text_row], 0
    ; Scrollback lives in unused VGA text VRAM; clear it on boot.
    mov edi, SB_BASE
    mov ecx, (SB_LINES * 80) / 4
    xor eax, eax
    rep stosd
    mov edi, VIEW_BUF
    mov ecx, 2000 / 4
    rep stosd
    mov dword [sb_head], 0
    mov dword [sb_count], 0
    mov dword [sb_view], 0
    popad
    ret

display_putpixel:
    ; EAX=colour, ECX=x, EDX=y
    push rax
    push rbx
    mov ebx, eax
    mov eax, edx
    movzx edx, word [pitch]
    mul edx                         ; EAX = y*pitch (bytes)
    push rcx
    shl ecx, 2
    add eax, ecx
    pop rcx
    add eax, [fb]
    mov [eax], ebx
    pop rbx
    pop rax
    ret

display_fill_rect_small:
    ; EAX=x, EBX=y, ESI=colour; fills CHAR_W x CHAR_H
    pushad
    mov [r_x], eax
    mov [r_y], ebx
    mov [r_x0], eax
    mov [r_y0], ebx
    mov [r_color], esi
.yloop:
    mov eax, [r_color]
    mov ecx, [r_x]
    mov edx, [r_y]
    call display_putpixel
    inc dword [r_x]
    mov eax, [r_x]
    sub eax, [r_x0]
    cmp al, CHAR_W
    jb .yloop
    inc dword [r_y]
    mov eax, [r_x0]                 ; reset X for the next row
    mov [r_x], eax
    mov eax, [r_y]
    sub eax, [r_y0]
    cmp al, CHAR_H
    jb .yloop
    popad
    ret

display_glyph:
    ; AL=char, ECX=x, EDX=y ; 8x16 VGA font at vga_font_8x16
    pushad
    mov [g_x], ecx
    mov [g_y], edx
    movzx eax, al
    imul eax, 16
    add eax, vga_font_8x16
    mov esi, eax
    xor ebx, ebx
.row:
    xor edi, edi
    mov di, [esi + ebx]
    xor ebp, ebp
.bit:
    test edi, 0x80
    jz .next
    mov eax, [fg]
    mov ecx, [g_x]
    add ecx, ebp
    mov edx, [g_y]
    add edx, ebx
    call display_putpixel
.next:
    shl edi, 1
    inc ebp
    cmp ebp, 8
    jb .bit
    inc ebx
    cmp ebx, 16
    jb .row
    popad
    ret

display_render_all:
    ; Repaint every cell from text_buf. Loop counters stay in EBX/EBP;
    ; helper calls are allowed to clobber EAX/ECX/EDX/ESI.
    pushad
    xor ebx, ebx                    ; row
.row:
    xor ebp, ebp                    ; col
.col:
    mov eax, ebx
    imul eax, 80
    add eax, ebp
    movzx eax, byte [text_buf + eax]
    mov [tmp_ch], al
    mov ecx, ebp
    imul ecx, CHAR_W                ; x
    mov edx, ebx
    shl edx, 4                      ; y
    push rbx                        ; save row counter
    mov eax, ecx
    mov ebx, edx
    mov esi, [bg]
    call display_fill_rect_small
    pop rbx                         ; restore row counter
    cmp byte [tmp_ch], 0
    je .next
    mov al, [tmp_ch]
    call display_glyph             ; ECX=x, EDX=y preserved by helper
.next:
    inc ebp
    cmp ebp, 80
    jb .col
    inc ebx
    cmp ebx, 25
    jb .row
    popad
    ret

display_render_view:
    ; Repaint 25 rows from the scrollback window selected by [sb_view].
    ; 0 = live text_buf; 1 = one line above the top, etc.
    pushad
    xor ebx, ebx                    ; screen row
.row:
    mov eax, [sb_count]
    sub eax, [sb_view]
    add eax, ebx                    ; history line index
    cmp eax, [sb_count]
    jb .from_sb
    sub eax, [sb_count]             ; row index inside text_buf
    imul eax, 80
    mov esi, text_buf
    add esi, eax
    jmp .src_ready
.from_sb:
    mov edx, [sb_head]
    sub edx, [sb_count]
    add edx, eax
    cmp edx, 0
    jge .ring_ok
    add edx, SB_LINES
.ring_ok:
    imul edx, 80
    mov esi, SB_BASE
    add esi, edx
.src_ready:
    ; snapshot this source line into view_buf (also makes it testable)
    mov eax, ebx
    imul eax, 80
    add eax, VIEW_BUF
    mov edi, eax
    push rsi
    mov ecx, 80
    rep movsb
    pop rsi
    xor ebp, ebp                    ; column
.col:
    movzx eax, byte [esi + ebp]
    mov [tmp_ch], al
    mov eax, ebp
    imul eax, CHAR_W                ; x
    mov ecx, eax
    mov edx, ebx
    shl edx, 4                      ; y
    push rbx
    mov eax, ecx
    mov ebx, edx
    mov esi, [bg]
    call display_fill_rect_small
    pop rbx
    cmp byte [tmp_ch], 0
    je .next
    mov al, [tmp_ch]
    mov ecx, ebp
    imul ecx, CHAR_W
    mov edx, ebx
    shl edx, 4
    call display_glyph
.next:
    inc ebp
    cmp ebp, 80
    jb .col
    inc ebx
    cmp ebx, 25
    jb .row

    ; status label in the top-right corner
    mov esi, scroll_label
    mov ecx, 74
.status:
    lodsb
    test al, al
    jz .status_done
    mov [tmp_ch], al
    mov eax, ecx
    imul eax, CHAR_W
    mov [g_x], eax
    mov dword [g_y], 0
    xor ebx, ebx
    push rsi                       ; keep the string pointer across the fill
    mov esi, [bg]
    call display_fill_rect_small
    pop rsi
    mov al, [tmp_ch]
    mov ecx, [g_x]
    xor edx, edx
    call display_glyph
    inc ecx
    jmp .status
.status_done:
    popad
    ret

display_leave_view:
    pushad
    mov dword [sb_view], 0
    call display_render_all
    call mouse_show
    popad
    ret

display_clear:
    pushad
    mov edi, [fb]
    mov eax, [bg]
    movzx ecx, word [sh]
    xor edx, edx
.row:
    push rcx
    movzx ecx, word [sw]
    rep stosd
    pop rcx
    inc edx
    cmp edx, ecx
    jb .row
    mov edi, text_buf
    mov al, 0x20
    mov ecx, 2000
    rep stosb
    mov dword [text_col], 0
    mov dword [text_row], 0
    popad
    ret

display_clear_current_cell:
    ; Erase the cell at [text_col],[text_row] in both framebuffer and shadow.
    pushad
    mov eax, [text_col]
    imul eax, CHAR_W                ; EAX = x
    mov ebx, [text_row]
    shl ebx, 4                      ; EBX = y
    mov esi, [bg]
    call display_fill_rect_small
    mov eax, [text_row]
    imul eax, 80
    add eax, [text_col]
    mov byte [text_buf + eax], 0x20
    popad
    ret

display_putc:
    ; AL = character
    pushad
    cmp al, 0x0A
    je .newline
    cmp al, 0x0D
    je .done
    cmp al, 0x08
    je .backspace
    mov [tmp_ch], al
    mov edx, [text_row]
    imul edx, 80
    add edx, [text_col]
    mov byte [text_buf + edx], al
    ; render cell
    mov eax, [text_col]
    imul eax, CHAR_W                ; EAX = x
    mov ebx, [text_row]
    shl ebx, 4                      ; EBX = y
    mov esi, [bg]
    call display_fill_rect_small
    mov al, [tmp_ch]
    mov ecx, [text_col]
    imul ecx, CHAR_W
    mov edx, [text_row]
    shl edx, 4
    call display_glyph
    inc dword [text_col]
    jmp .check
.newline:
    inc dword [text_row]
    mov dword [text_col], 0
    mov eax, [text_row]
    cmp eax, TEXT_ROWS
    jb .done
    call display_scroll            ; scroll on newline at the bottom row
    jmp .done
.backspace:
    ; text_col includes the prompt; erase at prompt_len + input_len - 1.
    mov eax, 6                      ; length of "DC32> "
    add eax, [input_len]
    dec eax
    mov [text_col], eax
    mov edx, [text_row]
    imul edx, 80
    add edx, [text_col]
    mov byte [text_buf + edx], 0x20
    mov eax, [text_col]
    imul eax, CHAR_W                ; EAX = x
    mov ebx, [text_row]
    shl ebx, 4                      ; EBX = y
    mov esi, [bg]
    call display_fill_rect_small
    jmp .done
.check:
    mov eax, TEXT_COLS
    cmp [text_col], eax
    jb .done
    mov dword [text_col], 0
    inc dword [text_row]
    mov eax, TEXT_ROWS
    cmp [text_row], eax
    jb .done
    call display_scroll
.done:
    popad
    ret

save_scrollback_line:
    pushad
    mov eax, [sb_head]
    imul eax, 80
    add eax, SB_BASE
    mov edi, eax
    mov esi, text_buf
    mov ecx, 80
    cld
    rep movsb
    inc dword [sb_head]
    cmp dword [sb_head], SB_LINES
    jb .head_ok
    mov dword [sb_head], 0
.head_ok:
    inc dword [sb_count]
    cmp dword [sb_count], SB_LINES
    jbe .count_ok
    mov dword [sb_count], SB_LINES
.count_ok:
    popad
    ret

display_scroll:
    pushad
    call save_scrollback_line      ; preserve the line that scrolls off
    ; shift framebuffer rows up by one
    mov esi, [fb]
    movzx eax, word [pitch]
    shl eax, 4
    add esi, eax
    mov edi, [fb]
    movzx ecx, word [sh]
    sub cx, CHAR_H
    movzx eax, word [pitch]
    imul eax, ecx
    shr eax, 2
    mov ecx, eax
    cld
    rep movsd
    movzx eax, word [sh]
    sub ax, CHAR_H
    movzx edx, word [pitch]
    imul eax, edx
    add eax, [fb]
    mov edi, eax
    mov eax, [bg]
    movzx ecx, word [sw]
    xor edx, edx
.clear:
    push rcx
    movzx ecx, word [sw]
    rep stosd
    pop rcx
    inc edx
    cmp edx, CHAR_H
    jb .clear
    mov esi, text_buf + 80
    mov edi, text_buf
    mov ecx, 80 * 24
    rep movsb
    mov edi, text_buf + 80 * 24
    mov al, 0x20
    mov ecx, 80
    rep stosb
    mov eax, TEXT_ROWS
    dec eax
    mov [text_row], eax
    popad
    ret

display_puts:
    pushad
.loop:
    lodsb
    test al, al
    jz .done
    call display_putc
    jmp .loop
.done:
    popad
    ret

display_newline:
    pushad
    mov al, 0x0A
    call display_putc
    popad
    ret

display_set_attr:
    pushad
    movzx eax, al
    and eax, 0x0F
    shl eax, 2
    mov eax, [palette + eax]
    mov [fg], eax
    popad
    ret

display_hex_nibble:
    cmp al, 10
    jb .digit
    add al, 'A' - 10
    jmp .show
.digit:
    add al, '0'
.show:
    call display_putc
    ret

display_put_hex8:
    pushad
    mov bl, al
    shr al, 4
    call display_hex_nibble
    mov al, bl
    and al, 0x0F
    call display_hex_nibble
    popad
    ret

display_put_hex16:
    pushad
    mov bx, ax
    mov al, bh
    call display_put_hex8
    mov al, bl
    call display_put_hex8
    popad
    ret

display_dump_hex:
    pushad
.loop:
    lodsb
    call display_put_hex8
    loop .loop
    popad
    ret

display_hline:
    pushad
    movzx eax, ax
    mov [r_x], eax
    movzx eax, bx
    mov [r_y], eax
    movzx eax, cx
    mov [r_x2], eax
    mov [r_color], edi
.loop:
    mov eax, [r_color]
    mov ecx, [r_x]
    mov edx, [r_y]
    call display_putpixel
    inc dword [r_x]
    mov eax, [r_x]
    cmp eax, [r_x2]
    jbe .loop
    popad
    ret

display_vline:
    pushad
    movzx eax, ax
    mov [r_y], eax
    movzx eax, bx
    mov [r_y2], eax
    movzx eax, cx
    mov [r_x], eax
    mov [r_color], edi
.loop:
    mov eax, [r_color]
    mov ecx, [r_x]
    mov edx, [r_y]
    call display_putpixel
    inc dword [r_y]
    mov eax, [r_y]
    cmp eax, [r_y2]
    jbe .loop
    popad
    ret

display_rect:
    pushad
    mov ax, [d_x1]
    mov bx, [d_y1]
    mov cx, [d_x2]
    call display_hline
    mov ax, [d_x1]
    mov bx, [d_y2]
    mov cx, [d_x2]
    call display_hline
    mov ax, [d_y1]
    mov bx, [d_y2]
    mov cx, [d_x1]
    call display_vline
    mov ax, [d_y1]
    mov bx, [d_y2]
    mov cx, [d_x2]
    call display_vline
    popad
    ret

fb       dd 0
pitch    dw 0
sw       dw 0
sh       dw 0
fg       dd 0x00FFFFFF
bg       dd 0x00000030
text_col dd 0
text_row dd 0
sb_head  dd 0
sb_count dd 0
sb_view  dd 0
scroll_label db "SCROLL", 0
tmp_ch   db 0
g_x      dd 0
g_y      dd 0
r_x      dd 0
r_y      dd 0
r_x0     dd 0
r_y0     dd 0
r_x2     dd 0
r_y2     dd 0
r_color  dd 0
d_x1     dw 0
d_y1     dw 0
d_x2     dw 0
d_y2     dw 0

palette:                         ; 0x00RRGGBB
    dd 0x00000000, 0x00000080, 0x00008000, 0x00008080
    dd 0x00800000, 0x00800080, 0x00808000, 0x00C0C0C0
    dd 0x000000FF, 0x0000FF00, 0x00FF0000, 0x0000FFFF
    dd 0x00FF00FF, 0x00FFFF00, 0x00FFFFFF, 0x00000000

%include "font.asm"

text_buf   times 2000 db 0x20
