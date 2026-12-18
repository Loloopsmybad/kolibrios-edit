; ============================================================
; Minimal shell for the 16-bit BIOS build
; ============================================================

shell_run:
.loop:
    call mouse_task
    call key_available
    jz .loop
    mov si, shell_prompt
    call puts
    call mouse_erase
    call read_line
    call mouse_save_cell
    call mouse_draw
    call shell_parse
    jmp .loop

shell_parse:
    ; Tokenises input_buf, finds the command, calls handler with SI=args.
    pusha
    mov si, input_buf
    call skip_spaces
    cmp byte [si], 0
    je .done
    mov di, si
.token:
    cmp byte [di], 0
    je .end
    cmp byte [di], ' '
    je .end
    inc di
    jmp .token
.end:
    cmp byte [di], 0
    jne .has_args
    mov [shell_args], di
    jmp .search
.has_args:
    mov byte [di], 0
    inc di
    mov [shell_args], di
.search:
    mov si, input_buf
    xor bx, bx
.next:
    mov ax, [cmd_table + bx]
    test ax, ax
    jz .unknown
    mov di, ax
    call str_equal
    jc .matched
    add bx, 4
    jmp .next
.matched:
    mov si, [shell_args]
    mov ax, [cmd_table + bx + 2]
    call ax
    jmp .done
.unknown:
    mov si, msg_unknown
    call puts
.done:
    popa
    ret

str_equal:
    ; DS:SI = input token, DS:DI = table name. CF=1 when equal.
    pusha
.loop:
    mov al, [si]
    cmp al, [di]
    jne .no
    test al, al
    jz .yes
    inc si
    inc di
    jmp .loop
.yes:
    stc
    jmp .done
.no:
    clc
.done:
    popa
    ret

parse_dec:
    ; SI = decimal string -> AX = value, CF=1 on bad input.
    push bx
    push cx
    xor ax, ax
.loop:
    mov cl, [si]
    test cl, cl
    jz .ok
    cmp cl, '0'
    jb .err
    cmp cl, '9'
    ja .err
    sub cl, '0'
    mov bx, 10
    mul bx
    add al, cl
    adc ah, 0
    inc si
    jmp .loop
.err:
    stc
    jmp .done
.ok:
    clc
.done:
    pop cx
    pop bx
    ret

; ---- Command handlers (SI = argument string) ----

shell_help:
    pusha
    mov si, help_text
    call puts
    popa
    ret

shell_clear:
    pusha
    call clear_screen
    popa
    ret

shell_echo:
    pusha
    call puts
    call newline
    popa
    ret

shell_ver:
    pusha
    mov si, ver_text
    call puts
    popa
    ret

shell_vbe:
    pusha
    mov si, vbe_label
    call puts
    mov ax, [vbe_info + 4]
    call put_hex16
    call newline
    mov si, mode_label
    call puts
    mov ax, [vbe_mode]
    call put_hex16
    mov si, size_label
    call puts
    mov ax, [mode_info + 18]
    call put_hex16
    mov si, x_label
    call puts
    mov ax, [mode_info + 20]
    call put_hex16
    mov si, bpp_label
    call puts
    xor ax, ax
    mov al, [mode_info + 25]
    call put_hex_byte
    call newline
    popa
    ret

shell_gfx:
    pusha
    call mouse_erase
    call vbe_set_mode
    jc .fallback
    mov eax, 0x00000030
    call vbe_clear
    mov ax, [g_width]
    dec ax
    mov [v_x2], ax
    mov ax, [g_height]
    dec ax
    mov [v_y2], ax
    mov word [v_x1], 40
    mov word [v_y1], 30
    mov dword [v_color], 0x00FFFF00
    call vbe_rect
    xor ax, ax
    mov bx, 120
    mov cx, [g_width]
    dec cx
    mov dword [v_color], 0x00FF0000
    call vbe_hline
    xor ax, ax
    mov bx, 140
    mov cx, [g_width]
    dec cx
    mov dword [v_color], 0x0000FF00
    call vbe_hline
    mov si, gfx_text
    call puts
    call newline
    jmp .wait
.fallback:
    mov ax, 0x0013
    int 0x10
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 64000
    mov al, 4
    rep stosb
    mov si, gfx_text
    call puts
.wait:
    call wait_key
    call set_text_mode
    call clear_screen
    call mouse_save_cell
    call mouse_draw
    popa
    ret

shell_mouse:
    pusha
    call skip_spaces
    cmp word [si], 'on'
    jne .try_off
    cmp byte [si + 2], 0
    jne .bad
    call mouse_install
    mov si, mouse_on_msg
    call puts
    jmp .done
.try_off:
    cmp word [si], 'of'
    jne .bad
    cmp byte [si + 2], 'f'
    jne .bad
    call mouse_disable
    mov si, mouse_off_msg
    call puts
    jmp .done
.bad:
    mov si, mouse_usage
    call puts
.done:
    popa
    ret

shell_pos:
    pusha
    mov si, pos_x
    call puts
    mov ax, [mouse_x]
    call put_hex16
    mov si, pos_y
    call puts
    mov ax, [mouse_y]
    call put_hex16
    mov si, pos_btn
    call puts
    xor ax, ax
    mov al, [mouse_buttons]
    call put_hex_byte
    call newline
    popa
    ret

shell_key:
    pusha
    mov si, key_label
    call puts
    mov ax, [last_key]
    call put_hex16
    call newline
    popa
    ret

shell_disk:
    pusha
    call parse_dec
    jc .bad
    xor bx, bx
    mov es, bx
    mov bx, disk_buf
    call disk_read
    jc .err
    mov si, disk_buf
    mov cx, 16
    call dump_bytes
    call newline
    jmp .done
.err:
    mov si, disk_err
    call puts
    jmp .done
.bad:
    mov si, disk_usage
    call puts
.done:
    popa
    ret

shell_reboot:
    jmp 0xFFFF:0x0000

shell_halt:
    mov si, halt_msg
    call puts
    cli
.hlt:
    hlt
    jmp .hlt

; ---- Command table ----

name_help   db "help", 0
name_cls    db "cls", 0
name_clear  db "clear", 0
name_echo   db "echo", 0
name_ver    db "ver", 0
name_vbe    db "vbe", 0
name_gfx    db "gfx", 0
name_mode   db "mode", 0
name_mouse  db "mouse", 0
name_pos    db "pos", 0
name_key    db "key", 0
name_disk   db "disk", 0
name_reboot db "reboot", 0
name_halt   db "halt", 0
name_exit   db "exit", 0

cmd_table:
    dw name_help,   shell_help
    dw name_cls,    shell_clear
    dw name_clear,  shell_clear
    dw name_echo,   shell_echo
    dw name_ver,    shell_ver
    dw name_vbe,    shell_vbe
    dw name_gfx,    shell_gfx
    dw name_mode,   shell_gfx
    dw name_mouse,  shell_mouse
    dw name_pos,    shell_pos
    dw name_key,    shell_key
    dw name_disk,   shell_disk
    dw name_reboot, shell_reboot
    dw name_halt,   shell_halt
    dw name_exit,   shell_halt
    dw 0, 0

; ---- Text ----

shell_prompt db "DemonCore> ", 0
msg_unknown  db "  Unknown command. Type 'help'.", 0
help_text:
    db "  help        show this list", 0x0D, 0x0A
    db "  clear/cls   clear the screen", 0x0D, 0x0A
    db "  echo <text> print text", 0x0D, 0x0A
    db "  ver         version info", 0x0D, 0x0A
    db "  vbe         VBE/mode info", 0x0D, 0x0A
    db "  gfx/mode    enter VBE graphics (any key to return)", 0x0D, 0x0A
    db "  mouse on|off  toggle PS/2 mouse cursor", 0x0D, 0x0A
    db "  pos         mouse position and buttons", 0x0D, 0x0A
    db "  key         last keycode", 0x0D, 0x0A
    db "  disk <n>    hexdump sector n", 0x0D, 0x0A
    db "  reboot      restart", 0x0D, 0x0A
    db "  halt/exit   stop the CPU", 0x0D, 0x0A, 0
ver_text     db "  DemonCore 16-bit | BIOS services | real mode", 0
vbe_label    db "  VBE: ", 0
mode_label   db "  Mode: ", 0
size_label   db "  Size: ", 0
x_label      db "x", 0
bpp_label    db "  bpp=", 0
gfx_text     db "  BIOS VBE graphics active!", 0
mouse_on_msg db "  Mouse enabled.", 0
mouse_off_msg db "  Mouse disabled.", 0
mouse_usage  db "  Usage: mouse on | mouse off", 0
pos_x        db "  X=", 0
pos_y        db " Y=", 0
pos_btn      db " Btn=", 0
key_label    db "  Last key AX=", 0
disk_usage   db "  Usage: disk <sector>", 0
disk_err     db "  Disk read error.", 0
halt_msg     db "  CPU halted. Press reset.", 0

align 16
disk_buf     times 16 db 0
shell_args   dw 0
