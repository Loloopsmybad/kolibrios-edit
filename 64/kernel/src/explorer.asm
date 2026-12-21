; Graphical FAT32 explorer window for the DemonCore desktop.

explorer_open:
    pushad
    call fat_init
    call fat_read_root
    call fat_count_entries
    mov dword [explorer_active], 1
    call explorer_draw
    popad
    ret

explorer_draw:
    pushad
    ; window background
    mov eax, 160
    mov ebx, 60
    mov ecx, 480
    mov edx, 400
    mov esi, 0x00101828
    call desktop_fill
    ; title bar
    mov eax, 160
    mov ebx, 60
    mov ecx, 480
    mov edx, 24
    mov esi, 0x00008080
    call desktop_fill
    mov eax, 168
    mov ebx, 66
    mov esi, explorer_title
    mov ecx, 0x00FFFFFF
    call desktop_text
    ; list entries
    mov esi, ROOT_BUF
    xor ebx, ebx                  ; entry index
.list:
    cmp byte [esi], 0
    je .done
    cmp byte [esi], 0xE5
    je .next
    ; print name (11 bytes, 8.3)
    mov eax, 168
    mov edx, ebx
    imul edx, 20
    add edx, 100
    push rdx
    push rsi
    mov ecx, 0x00FFFFFF
    call explorer_name
    pop rsi
    pop rdx
.next:
    add esi, 32
    inc ebx
    cmp ebx, 16
    jb .list
.done:
    popad
    ret

; ESI = entry, EAX=x, EDX=y, ECX=colour
explorer_name:
    pushad
    mov [ex_x], eax
    mov [ex_y], edx
    mov [ex_color], ecx
    push qword [fg]
    mov eax, ecx
    mov [fg], eax
    mov edi, 0
.name8:
    cmp edi, 8
    jae .dot
    mov al, [esi + edi]
    cmp al, 0x20
    je .dot
    mov ecx, [ex_x]
    mov edx, [ex_y]
    call display_glyph
    add dword [ex_x], CHAR_W
    inc edi
    jmp .name8
.dot:
    mov al, '.'
    mov ecx, [ex_x]
    mov edx, [ex_y]
    call display_glyph
    add dword [ex_x], CHAR_W
    mov edi, 0
.ext3:
    cmp edi, 3
    jae .done
    mov al, [esi + 8 + edi]
    cmp al, 0x20
    je .done
    mov ecx, [ex_x]
    mov edx, [ex_y]
    call display_glyph
    add dword [ex_x], CHAR_W
    inc edi
    jmp .ext3
.done:
    pop qword [fg]
    popad
    ret

ex_x       dd 0
ex_y       dd 0
ex_color   dd 0

explorer_active dd 0
explorer_title db "DemonCore Explorer - FAT32", 0

; Handle a key while the explorer is focused.
explorer_key:
    cmp al, 'q'
    je .close
    cmp al, 0x1B
    je .close
    xor al, al
    ret
.close:
    mov byte [desk_mode], 1
    mov byte [desk_win], 0
    mov dword [explorer_active], 0
    call desktop_draw
    xor al, al
    ret
