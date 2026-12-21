; DemonCore 64-bit text editor (desktop mode 7).
; A simple line-based editor with a text buffer; typed keys are stored and
; rendered through the same display driver as the shell.

ED_X    equ 200
ED_Y    equ 80
ED_W    equ 480
ED_H    equ 320
ED_COLS equ 60
ED_ROWS equ 18

editor_open:
    mov byte [desk_mode], 7
    mov byte [desk_win], 1
    mov dword [editor_len], 0
    call desktop_draw
    ret

editor_draw:
    pushad
    mov eax, ED_X
    mov ebx, ED_Y
    mov ecx, ED_W
    mov edx, ED_H
    mov esi, 0x00F0F0F0
    call desktop_fill
    mov eax, ED_X
    mov ebx, ED_Y
    mov ecx, ED_W
    mov edx, 24
    mov esi, 0x00008080
    call desktop_fill
    mov eax, ED_X + 8
    mov ebx, ED_Y + 4
    mov esi, editor_title
    mov ecx, 0x00FFFFFF
    call desktop_text
    ; render buffer rows
    xor ebx, ebx                    ; row
.erow:
    cmp ebx, ED_ROWS
    jae .edone
    mov eax, EB_X
    mov edx, ebx
    imul edx, 16
    add edx, ED_Y + 32
    mov [ed_row], edx
    mov eax, ebx
    imul eax, ED_COLS
    mov [ed_idx], eax
    xor ebp, ebp                    ; col
.ecol:
    cmp ebp, ED_COLS
    jae .enextrow
    mov eax, [ed_idx]
    add eax, ebp
    cmp eax, [editor_len]
    jae .enextrow
    mov al, [editor_buf + eax]
    cmp al, 0x0A
    je .enextrow
    cmp al, 0x20
    jb .enextrow
    mov ecx, ED_X + 8
    mov edx, ebp
    shl edx, 3
    add ecx, edx
    mov edx, [ed_row]
    call display_glyph
    inc ebp
    jmp .ecol
.enextrow:
    inc ebx
    jmp .erow
.edone:
    ; caret
    mov eax, ED_X + 8
    mov edx, [editor_len]
    and edx, (ED_COLS - 1)
    shl edx, 3
    add eax, edx
    mov edx, ED_Y + 32
    mov ecx, 0x00FFFFFF
    call display_glyph
    call mouse_save_bg
    call mouse_draw_arrow
    popad
    ret

editor_key:
    ; AL = key; 0 = consumed
    cmp al, 0x0D
    je .newline
    cmp al, 0x0E
    je .backspace
    cmp al, 0x08
    je .backspace
    cmp al, 0x1B
    je .close
    cmp al, 'q'
    je .close
    cmp al, 0x20
    jb .done
    cmp al, 0x7F
    jae .done
    mov ebx, [editor_len]
    cmp ebx, ED_COLS * ED_ROWS - 1
    jae .done
    mov [editor_buf + ebx], al
    inc ebx
    mov [editor_len], ebx
    jmp .redraw
.backspace:
    cmp dword [editor_len], 0
    je .done
    dec dword [editor_len]
    jmp .redraw
.newline:
    mov ebx, [editor_len]
    cmp ebx, ED_COLS * ED_ROWS - 1
    jae .done
    mov byte [editor_buf + ebx], 0x0A
    inc ebx
    mov [editor_len], ebx
    jmp .redraw
.close:
    mov byte [desk_mode], 1
    mov byte [desk_win], 0
    call desktop_draw
    jmp .done
.redraw:
    call editor_draw
.done:
    xor al, al
    ret

EB_X        equ ED_X
editor_len  dd 0
ed_row      dd 0
ed_idx      dd 0
editor_buf  times ED_COLS * ED_ROWS db 0
editor_title db "TEXT EDITOR  (type to edit, q/Esc to close)", 0
