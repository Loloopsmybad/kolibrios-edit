; ============================================================
; BIOS display driver - VESA VBE 2.0 (real mode)
;
; All hardware access goes through INT 10h. The linear framebuffer
; lives above 1 MiB, which real mode cannot address, so this driver
; uses VBE banked (windowed) modes and switches banks with AX=4F05h.
; ============================================================

; ---- Basic text-mode helpers ----

set_text_mode:
    pusha
    mov ax, 0x0003
    int 0x10
    popa
    ret

clear_screen:
    pusha
    mov ax, 0x0600
    mov bh, 0x1F
    mov cx, 0x0000
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    xor bh, bh
    xor dx, dx
    int 0x10
    popa
    ret

; ---- VBE controller info (AX=4F00h) ----

vbe_detect:
    ; Fills vbe_info (256 bytes). CF set on failure.
    pusha
    mov ax, vbe_info
    shr ax, 4
    mov es, ax
    mov ax, vbe_info
    and ax, 0x000F
    mov di, ax
    mov dword [es:di], 0x32454256   ; "VBE2"
    mov ax, 0x4F00
    int 0x10
    cmp ax, 0x004F
    jne .fail
    clc
    jmp .done
.fail:
    stc
.done:
    popa
    ret

; ---- Find a suitable windowed 32/16-bpp graphics mode ----

vbe_find_mode:
    ; On success: CF=0, vbe_mode = mode number, mode_info filled.
    pusha
    mov ax, [vbe_info + 14]
    mov [vbe_list_off], ax
    mov ax, [vbe_info + 16]
    mov [vbe_list_seg], ax
.scan:
    mov ax, [vbe_list_seg]
    mov es, ax
    mov di, [vbe_list_off]
    mov cx, [es:di]
    cmp cx, 0xFFFF
    je .none
    add word [vbe_list_off], 2

    ; Ask the BIOS for this mode's info block.
    mov ax, mode_info
    shr ax, 4
    mov es, ax
    mov ax, mode_info
    and ax, 0x000F
    mov di, ax
    mov ax, 0x4F01
    int 0x10
    cmp ax, 0x004F
    jne .scan

    ; Need: supported (bit 0), graphics (bit 4), VGA-compatible (bit 5).
    ; Bit 6 means "windowed framebuffer NOT available" -> must be clear.
    mov dx, [mode_info]
    and dx, 0x0031
    cmp dx, 0x0031
    jne .scan
    test word [mode_info], 0x0040
    jnz .scan

    ; Prefer 32-bpp, accept 16-bpp.
    cmp byte [mode_info + 25], 32
    je .candidate
    cmp byte [mode_info + 25], 16
    jne .scan
.candidate:
    cmp word [mode_info + 18], 800
    jb .scan
    cmp word [mode_info + 20], 600
    jb .scan

    mov [vbe_mode], cx
    clc
    jmp .done
.none:
    stc
.done:
    popa
    ret

; ---- Set the chosen mode and cache its geometry ----

vbe_set_mode:
    pusha
    mov bx, [vbe_mode]
    mov ax, 0x4F02
    int 0x10
    cmp ax, 0x004F
    jne .fail

    mov ax, [mode_info + 18]
    mov [g_width], ax
    mov ax, [mode_info + 20]
    mov [g_height], ax
    mov ax, [mode_info + 16]
    mov [g_pitch], ax
    mov ax, [mode_info + 4]
    mov [g_gran], ax
    mov ax, [mode_info + 8]
    mov [g_seg], ax
    mov al, [mode_info + 25]
    mov [g_bpp], al

    ; bytes per pixel
    cmp al, 32
    je .bpp32
    cmp al, 16
    je .bpp16
    mov byte [g_bpp_bytes], 1
    jmp .geom
.bpp16:
    mov byte [g_bpp_bytes], 2
    jmp .geom
.bpp32:
    mov byte [g_bpp_bytes], 4
.geom:
    ; granularity in bytes (32-bit)
    movzx eax, word [g_gran]
    shl eax, 10
    mov [g_gran_bytes], eax

    ; total framebuffer size and bank count
    xor edx, edx
    mov ax, [g_height]
    mul word [g_pitch]
    shl edx, 16
    or eax, edx
    mov [g_total_bytes], eax
    xor edx, edx
    div dword [g_gran_bytes]
    mov [g_bank_count], al
    test edx, edx
    jz .ok
    inc byte [g_bank_count]
.ok:
    clc
    jmp .done
.fail:
    stc
.done:
    popa
    ret

; ---- Switch video window bank ----

vbe_set_bank:
    ; IN: bank_num (byte)
    pusha
    mov ax, 0x4F05
    xor bh, bh             ; window A
    mov dl, [bank_num]
    int 0x10
    cmp ax, 0x004F
    jne .fail
    clc
    jmp .done
.fail:
    stc
.done:
    popa
    ret

; ---- Clear the whole screen to a 32-bit colour ----

vbe_clear:
    ; IN: EAX = colour (0x00RRGGBB)
    pusha
    mov [g_color], eax
    mov byte [bank_num], 0       ; start at bank 0
.bank:
    call vbe_set_bank
    jc .done
    mov ax, [g_seg]
    mov es, ax
    xor di, di

    ; pixels per bank = gran_bytes / bpp_bytes
    mov eax, [g_gran_bytes]
    xor edx, edx
    div word [g_bpp_bytes]
    mov ecx, eax

    mov eax, [g_color]
    cmp byte [g_bpp], 32
    je .b32
    cmp byte [g_bpp], 16
    je .b16
    rep stosb
    jmp .next
.b16:
    rep stosw
    jmp .next
.b32:
    rep stosd
.next:
    inc byte [bank_num]
    mov al, [bank_num]
    cmp al, [g_bank_count]
    jb .bank
.done:
    popa
    ret

; ---- Draw one pixel ----

vbe_putpixel:
    ; IN: AX=x, BX=y, ECX=colour
    pusha
    movzx eax, ax
    movzx ebx, bx
    movzx edx, word [g_pitch]
    imul ebx, edx
    movzx edx, byte [g_bpp_bytes]
    imul eax, edx
    add eax, ebx                  ; byte offset in framebuffer

    xor edx, edx
    div dword [g_gran_bytes]      ; EAX=bank, EDX=offset in bank
    mov [bank_num], al
    call vbe_set_bank
    jc .done

    mov ax, [g_seg]
    mov es, ax
    mov di, dx
    cmp byte [g_bpp], 32
    je .b32
    cmp byte [g_bpp], 16
    je .b16
    mov [es:di], cl
    jmp .done
.b16:
    mov [es:di], cx
    jmp .done
.b32:
    mov [es:di], ecx
.done:
    popa
    ret

; ---- Rectangle outline ----

vbe_rect:
    ; IN: v_x1, v_y1, v_x2, v_y2, v_color
    pusha
    mov ax, [v_x1]
    mov bx, [v_y1]
    mov cx, [v_x2]
    call vbe_hline
    mov ax, [v_x1]
    mov bx, [v_y2]
    mov cx, [v_x2]
    call vbe_hline
    mov ax, [v_y1]
    mov bx, [v_y2]
    mov cx, [v_x1]
    call vbe_vline
    mov ax, [v_y1]
    mov bx, [v_y2]
    mov cx, [v_x2]
    call vbe_vline
    popa
    ret

vbe_hline:
    ; IN: AX=x1, BX=y, CX=x2, v_color
    pusha
    mov [v_y], bx
    mov [v_x2], cx
.loop:
    mov [v_x], ax
    mov eax, [v_color]
    mov ecx, eax
    mov bx, [v_y]
    call vbe_putpixel
    inc ax
    cmp ax, [v_x2]
    jbe .loop
    popa
    ret

vbe_vline:
    ; IN: AX=y1, BX=y2, CX=x, v_color
    pusha
    mov [v_x], cx
    mov [v_y2], bx
.loop:
    mov [v_y], ax
    mov eax, [v_color]
    mov ecx, eax
    mov ax, [v_x]
    mov bx, [v_y]
    call vbe_putpixel
    inc word [v_y]
    mov ax, [v_y]
    cmp ax, [v_y2]
    jbe .loop
    popa
    ret

; ---- Data ----

align 16
vbe_info    times 256 db 0
mode_info   times 256 db 0

vbe_mode        dw 0
vbe_list_off    dw 0
vbe_list_seg    dw 0

g_width       dw 0
g_height      dw 0
g_pitch       dw 0
g_gran        dw 0
g_seg         dw 0
g_bpp         db 0
g_bpp_bytes   db 4
g_bank_count  db 0
bank_num      db 0
g_gran_bytes  dd 0
g_total_bytes dd 0
g_color       dd 0

v_x     dw 0
v_y     dw 0
v_x1    dw 0
v_y1    dw 0
v_x2    dw 0
v_y2    dw 0
v_color dd 0
