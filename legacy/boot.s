; ============================================================
; DemonCore v0.4 - Bare Metal Terminal OS
; Fixed addressing, persistent files, editor, mouse cursor
; ============================================================

; ---- Disk Layout ----
; Sector 0:   Boot sector
; Sectors 1-35: Kernel (loaded to 0x8000)
; Sector 64:  VFS directory table (16 entries x 32 bytes)
; Sectors 65+: File data

VFS_DIR_SECTOR  equ 64
VFS_DATA_START  equ 65
VFS_MAX_ENTRIES equ 16
VFS_ENTRY_SIZE  equ 32
DISK_DRIVE      equ 0x80
SPT             equ 63      ; sectors per track
HPC             equ 16      ; heads per cylinder

; ============================================================
; Boot Sector
; ============================================================
org 0x8000
[BITS 16]

; ---- Boot Sector (position-independent, loads at 0x7C00) ----
start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    ; Load kernel from disk (35 sectors from LBA 1 to 0x8000)
    mov ah, 0x02
    mov al, 35
    mov bx, 0x8000
    mov ch, 0
    mov cl, 2          ; CHS sector 2 = LBA 1
    mov dh, 0
    mov dl, DISK_DRIVE
    int 0x13

    jmp 0x0000:0x8000

times 510-($-$$) db 0
dw 0xAA55

; ---- Kernel ----

; ---- Initialize ----
    ; Set text mode 80x25
    mov ax, 0x0003
    int 0x10

    ; Load VFS directory from disk
    call vfs_load

    ; Clear screen
    call clear_screen
    call draw_titlebar

    ; Print welcome
    mov si, welcome_msg
    call print_string
    call newline
    mov si, help_hint
    call print_string
    call newline
    call print_prompt

; ============================================================
; Main loop - keyboard + mouse polling
; ============================================================
.mainloop:
    ; Check if key available (non-blocking)
    mov ah, 0x01
    int 0x16
    jz .no_key

    ; Key available - read it
    mov ah, 0x00
    int 0x16

    cmp al, 0x0D
    je .handle_enter
    cmp al, 0x08
    je .handle_backspace
    cmp al, 0x0C
    je .handle_clear
    cmp al, 0x1B
    je .mainloop
    cmp al, 0x20
    jb .mainloop

    ; Echo character
    mov ah, 0x0E
    mov bh, 0
    int 0x10

    ; Store in input buffer
    mov bx, [input_len]
    cmp bx, 127
    jae .mainloop
    mov [input_buf + bx], al
    inc word [input_len]
    jmp .mainloop

.no_key:
    ; Poll mouse if enabled
    cmp byte [mouse_on], 1
    jne .mainloop
    call mouse_poll
    jmp .mainloop

.handle_backspace:
    cmp word [input_len], 0
    je .mainloop
    dec word [input_len]
    mov ah, 0x0E
    mov al, 0x08
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .mainloop

.handle_clear:
    call clear_screen
    call draw_titlebar
    call print_prompt
    jmp .mainloop

; ---- Handle Enter ----
.handle_enter:
    call newline
    mov bx, [input_len]
    mov byte [input_buf + bx], 0

    mov si, input_buf
    call skip_spaces
    cmp byte [si], 0
    je .cmd_done

    mov [cmd_start], si

    ; ---- Command dispatch ----
    ; help
    cmp word [si], 'he'
    jne .try_echo
    cmp byte [si+2], 'l'
    jne .try_echo
    cmp byte [si+3], 'p'
    jne .try_echo
    cmp byte [si+4], ' '
    je .chk_h1
    cmp byte [si+4], 0
    jne .try_echo
    call cmd_help
    jmp .cmd_done
.chk_h1:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .try_echo
    cmp byte [si+2], 0
    jne .try_echo
    mov si, h_help
    call print_string
    jmp .cmd_done

.try_echo:
    mov si, [cmd_start]
    cmp word [si], 'ec'
    jne .try_ver
    cmp byte [si+2], 'h'
    jne .try_ver
    cmp byte [si+3], 'o'
    jne .try_ver
    cmp byte [si+4], ' '
    je .echo_args
    cmp byte [si+4], 0
    jne .try_ver
    call newline
    jmp .cmd_done
.echo_args:
    add si, 5
    cmp word [si], '-h'
    jne .echo_print
    cmp byte [si+2], 0
    jne .echo_print
    mov si, h_echo
    call print_string
    jmp .cmd_done
.echo_print:
    mov si, [cmd_start]
    add si, 5
    call print_string
    jmp .cmd_done

.try_ver:
    mov si, [cmd_start]
    cmp word [si], 've'
    jne .try_cls
    cmp byte [si+2], 'r'
    jne .try_cls
    cmp byte [si+3], ' '
    je .chk_h_ver
    cmp byte [si+3], 0
    jne .try_cls
    call cmd_ver
    jmp .cmd_done
.chk_h_ver:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_cls
    cmp byte [si+2], 0
    jne .try_cls
    mov si, h_ver
    call print_string
    jmp .cmd_done

.try_cls:
    mov si, [cmd_start]
    cmp word [si], 'cl'
    jne .try_date
    cmp byte [si+2], 's'
    jne .try_date
    cmp byte [si+3], ' '
    je .chk_h_cls
    cmp byte [si+3], 0
    jne .try_date
    call clear_screen
    call draw_titlebar
    jmp .cmd_done
.chk_h_cls:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_date
    cmp byte [si+2], 0
    jne .try_date
    mov si, h_cls
    call print_string
    jmp .cmd_done

.try_date:
    mov si, [cmd_start]
    cmp dword [si], 'date'
    jne .try_time
    cmp byte [si+4], ' '
    je .chk_h_date
    cmp byte [si+4], 0
    jne .try_time
    call cmd_date
    jmp .cmd_done
.chk_h_date:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .try_time
    cmp byte [si+2], 0
    jne .try_time
    mov si, h_date
    call print_string
    jmp .cmd_done

.try_time:
    mov si, [cmd_start]
    cmp dword [si], 'time'
    jne .try_reboot
    cmp byte [si+4], ' '
    je .chk_h_time
    cmp byte [si+4], 0
    jne .try_reboot
    call cmd_time
    jmp .cmd_done
.chk_h_time:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .try_reboot
    cmp byte [si+2], 0
    jne .try_reboot
    mov si, h_time
    call print_string
    jmp .cmd_done

.try_reboot:
    mov si, [cmd_start]
    cmp dword [si], 'rebo'
    jne .try_halt
    cmp word [si+4], 'ot'
    jne .try_halt
    cmp byte [si+6], ' '
    je .chk_h_reboot
    cmp byte [si+6], 0
    jne .try_halt
    lidt [idt_zero]
    int 3
.chk_h_reboot:
    lea si, [si+7]
    cmp word [si], '-h'
    jne .try_halt
    cmp byte [si+2], 0
    jne .try_halt
    mov si, h_reboot
    call print_string
    jmp .cmd_done

.try_halt:
    mov si, [cmd_start]
    cmp dword [si], 'halt'
    jne .try_mem
    cmp byte [si+4], ' '
    je .chk_h_halt
    cmp byte [si+4], 0
    jne .try_mem
    mov si, halt_msg
    call print_string
    cli
.halt_loop:
    hlt
    jmp .halt_loop
.chk_h_halt:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .try_mem
    cmp byte [si+2], 0
    jne .try_mem
    mov si, h_halt
    call print_string
    jmp .cmd_done

.try_mem:
    mov si, [cmd_start]
    cmp word [si], 'me'
    jne .try_cpu
    cmp byte [si+2], 'm'
    jne .try_cpu
    cmp byte [si+3], ' '
    je .chk_h_mem
    cmp byte [si+3], 0
    jne .try_cpu
    call cmd_mem
    jmp .cmd_done
.chk_h_mem:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_cpu
    cmp byte [si+2], 0
    jne .try_cpu
    mov si, h_mem
    call print_string
    jmp .cmd_done

.try_cpu:
    mov si, [cmd_start]
    cmp word [si], 'cp'
    jne .try_color
    cmp byte [si+2], 'u'
    jne .try_color
    cmp byte [si+3], ' '
    je .chk_h_cpu
    cmp byte [si+3], 0
    jne .try_color
    call cmd_cpu
    jmp .cmd_done
.chk_h_cpu:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_color
    cmp byte [si+2], 0
    jne .try_color
    mov si, h_cpu
    call print_string
    jmp .cmd_done

.try_color:
    mov si, [cmd_start]
    cmp word [si], 'co'
    jne .try_dir
    cmp byte [si+2], 'l'
    jne .try_dir
    cmp byte [si+3], 'o'
    jne .try_dir
    cmp byte [si+4], 'r'
    jne .try_dir
    cmp byte [si+5], ' '
    je .color_args
    cmp byte [si+5], 0
    jne .try_dir
    mov si, h_color
    call print_string
    jmp .cmd_done
.color_args:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .color_parse
    cmp byte [si+2], 0
    jne .color_parse
    mov si, h_color
    call print_string
    jmp .cmd_done
.color_parse:
    mov si, [cmd_start]
    add si, 6
    call parse_hex_byte
    jc .color_err
    mov [bg_color], al
    call clear_screen
    call draw_titlebar
    jmp .cmd_done
.color_err:
    mov si, err_bad_color
    call print_string
    jmp .cmd_done

.try_dir:
    mov si, [cmd_start]
    cmp word [si], 'di'
    jne .try_ls
    cmp byte [si+2], 'r'
    jne .try_ls
    cmp byte [si+3], ' '
    je .chk_h_dir
    cmp byte [si+3], 0
    jne .try_ls
    call cmd_dir
    jmp .cmd_done
.chk_h_dir:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_ls
    cmp byte [si+2], 0
    jne .try_ls
    mov si, h_dir
    call print_string
    jmp .cmd_done

.try_ls:
    mov si, [cmd_start]
    cmp word [si], 'ls'
    jne .try_type
    cmp byte [si+2], ' '
    je .chk_h_ls
    cmp byte [si+2], 0
    jne .try_type
    call cmd_dir
    jmp .cmd_done
.chk_h_ls:
    lea si, [si+3]
    cmp word [si], '-h'
    jne .try_type
    cmp byte [si+2], 0
    jne .try_type
    mov si, h_dir
    call print_string
    jmp .cmd_done

.try_type:
    mov si, [cmd_start]
    cmp word [si], 'ty'
    jne .try_cat
    cmp byte [si+2], 'p'
    jne .try_cat
    cmp byte [si+3], 'e'
    jne .try_cat
    cmp byte [si+4], ' '
    je .type_args
    cmp byte [si+4], 0
    jne .try_cat
    mov si, h_type
    call print_string
    jmp .cmd_done
.type_args:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .type_go
    cmp byte [si+2], 0
    jne .type_go
    mov si, h_type
    call print_string
    jmp .cmd_done
.type_go:
    mov si, [cmd_start]
    add si, 5
    call cmd_type
    jmp .cmd_done

.try_cat:
    mov si, [cmd_start]
    cmp word [si], 'ca'
    jne .try_create
    cmp byte [si+2], 't'
    jne .try_create
    cmp byte [si+3], ' '
    je .cat_args
    cmp byte [si+3], 0
    jne .try_create
    mov si, h_type
    call print_string
    jmp .cmd_done
.cat_args:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .cat_go
    cmp byte [si+2], 0
    jne .cat_go
    mov si, h_type
    call print_string
    jmp .cmd_done
.cat_go:
    mov si, [cmd_start]
    add si, 4
    call cmd_type
    jmp .cmd_done

.try_create:
    mov si, [cmd_start]
    cmp dword [si], 'crea'
    jne .try_edit
    cmp byte [si+4], 't'
    jne .try_edit
    cmp byte [si+5], 'e'
    jne .try_edit
    cmp byte [si+6], ' '
    je .create_args
    cmp byte [si+6], 0
    jne .try_edit
    mov si, h_create
    call print_string
    jmp .cmd_done
.create_args:
    lea si, [si+7]
    cmp word [si], '-h'
    jne .create_go
    cmp byte [si+2], 0
    jne .create_go
    mov si, h_create
    call print_string
    jmp .cmd_done
.create_go:
    mov si, [cmd_start]
    add si, 7
    call cmd_create
    jmp .cmd_done

.try_edit:
    mov si, [cmd_start]
    cmp word [si], 'ed'
    jne .try_del
    cmp byte [si+2], 'i'
    jne .try_del
    cmp byte [si+3], 't'
    jne .try_del
    cmp byte [si+4], ' '
    je .edit_args
    cmp byte [si+4], 0
    jne .try_del
    mov si, h_edit
    call print_string
    jmp .cmd_done
.edit_args:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .edit_go
    cmp byte [si+2], 0
    jne .edit_go
    mov si, h_edit
    call print_string
    jmp .cmd_done
.edit_go:
    mov si, [cmd_start]
    add si, 5
    call cmd_edit
    jmp .cmd_done

.try_del:
    mov si, [cmd_start]
    cmp word [si], 'de'
    jne .try_mkdir
    cmp byte [si+2], 'l'
    jne .try_mkdir
    cmp byte [si+3], ' '
    je .del_args
    cmp byte [si+3], 0
    jne .try_mkdir
    mov si, h_del
    call print_string
    jmp .cmd_done
.del_args:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .del_go
    cmp byte [si+2], 0
    jne .del_go
    mov si, h_del
    call print_string
    jmp .cmd_done
.del_go:
    mov si, [cmd_start]
    add si, 4
    call cmd_del
    jmp .cmd_done

.try_mkdir:
    mov si, [cmd_start]
    cmp word [si], 'mk'
    jne .try_rd
    cmp byte [si+2], 'd'
    jne .try_rd
    cmp byte [si+3], 'i'
    jne .try_rd
    cmp byte [si+4], 'r'
    jne .try_rd
    cmp byte [si+5], ' '
    je .mkdir_args
    cmp byte [si+5], 0
    jne .try_rd
    mov si, h_mkdir
    call print_string
    jmp .cmd_done
.mkdir_args:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .mkdir_go
    cmp byte [si+2], 0
    jne .mkdir_go
    mov si, h_mkdir
    call print_string
    jmp .cmd_done
.mkdir_go:
    mov si, [cmd_start]
    add si, 6
    call cmd_mkdir
    jmp .cmd_done

.try_rd:
    mov si, [cmd_start]
    cmp word [si], 'rd'
    jne .try_mouse
    cmp byte [si+2], ' '
    je .rd_args
    cmp byte [si+2], 'i'
    je .try_rmdir
    cmp byte [si+2], 0
    jne .try_mouse
    mov si, h_rd
    call print_string
    jmp .cmd_done
.rd_args:
    lea si, [si+3]
    cmp word [si], '-h'
    jne .rd_go
    cmp byte [si+2], 0
    jne .rd_go
    mov si, h_rd
    call print_string
    jmp .cmd_done
.rd_go:
    mov si, [cmd_start]
    add si, 3
    call cmd_del
    jmp .cmd_done

.try_rmdir:
    mov si, [cmd_start]
    cmp dword [si], 'rdir'
    jne .try_mouse
    cmp byte [si+4], ' '
    je .rmdir_args
    cmp byte [si+4], 0
    jne .try_mouse
    mov si, h_rd
    call print_string
    jmp .cmd_done
.rmdir_args:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .rmdir_go
    cmp byte [si+2], 0
    jne .rmdir_go
    mov si, h_rd
    call print_string
    jmp .cmd_done
.rmdir_go:
    mov si, [cmd_start]
    add si, 5
    call cmd_del
    jmp .cmd_done

.try_mouse:
    mov si, [cmd_start]
    cmp dword [si], 'mous'
    jne .try_vga
    cmp byte [si+4], 'e'
    jne .try_vga
    cmp byte [si+5], ' '
    je .mouse_args
    cmp byte [si+5], 0
    jne .try_vga
    call cmd_mouse_toggle
    jmp .cmd_done
.mouse_args:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .mouse_on_off
    cmp byte [si+2], 0
    jne .mouse_on_off
    mov si, h_mouse
    call print_string
    jmp .cmd_done
.mouse_on_off:
    mov si, [cmd_start]
    add si, 6
    cmp word [si], 'on'
    jne .mouse_try_off
    cmp byte [si+2], 0
    jne .try_vga
    call mouse_enable
    jmp .cmd_done
.mouse_try_off:
    cmp word [si], 'of'
    jne .try_vga
    cmp byte [si+2], 'f'
    jne .try_vga
    cmp byte [si+3], 0
    jne .try_vga
    call mouse_disable
    jmp .cmd_done

.try_vga:
    mov si, [cmd_start]
    cmp word [si], 'vg'
    jne .try_vga80
    cmp byte [si+2], 'a'
    jne .try_vga80
    cmp byte [si+3], ' '
    je .chk_h_vga
    cmp byte [si+3], 0
    jne .try_vga80
    call cmd_vga
    jmp .cmd_done
.chk_h_vga:
    lea si, [si+4]
    cmp word [si], '-h'
    jne .try_vga80
    cmp byte [si+2], 0
    jne .try_vga80
    mov si, h_vga
    call print_string
    jmp .cmd_done

.try_vga80:
    mov si, [cmd_start]
    cmp word [si], 'vg'
    jne .try_paint
    cmp byte [si+2], 'a'
    jne .try_paint
    cmp byte [si+3], '8'
    jne .try_paint
    cmp byte [si+4], '0'
    jne .try_paint
    cmp byte [si+5], ' '
    je .chk_h_vga80
    cmp byte [si+5], 0
    jne .try_paint
    mov ax, 0x0003
    int 0x10
    mov word [input_len], 0
    call clear_screen
    call draw_titlebar
    jmp .cmd_done
.chk_h_vga80:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .try_paint
    cmp byte [si+2], 0
    jne .try_paint
    mov si, h_vga80
    call print_string
    jmp .cmd_done

.try_paint:
    mov si, [cmd_start]
    cmp dword [si], 'pain'
    jne .try_dot
    cmp byte [si+4], 't'
    jne .try_dot
    cmp byte [si+5], ' '
    je .chk_h_paint
    cmp byte [si+5], 0
    jne .try_dot
    call cmd_paint
    jmp .cmd_done
.chk_h_paint:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .try_dot
    cmp byte [si+2], 0
    jne .try_dot
    mov si, h_paint
    call print_string
    jmp .cmd_done

.try_dot:
    mov si, [cmd_start]
    cmp word [si], 'do'
    jne .try_hostname
    cmp byte [si+2], 't'
    jne .try_hostname
    cmp byte [si+3], ' '
    jne .try_hostname
    call cmd_dot
    jmp .cmd_done

.try_hostname:
    mov si, [cmd_start]
    cmp dword [si], 'host'
    jne .try_whoami
    cmp byte [si+4], 'n'
    jne .try_whoami
    cmp byte [si+5], 'a'
    jne .try_whoami
    cmp byte [si+6], 'm'
    jne .try_whoami
    cmp byte [si+7], 'e'
    jne .try_whoami
    cmp byte [si+8], ' '
    je .chk_h_hostname
    cmp byte [si+8], 0
    jne .try_whoami
    mov si, hostname_str
    call print_string
    jmp .cmd_done
.chk_h_hostname:
    lea si, [si+9]
    cmp word [si], '-h'
    jne .try_whoami
    cmp byte [si+2], 0
    jne .try_whoami
    mov si, h_hostname
    call print_string
    jmp .cmd_done

.try_whoami:
    mov si, [cmd_start]
    cmp dword [si], 'who'
    jne .try_uptime
    cmp byte [si+4], 'a'
    jne .try_uptime
    cmp byte [si+5], 'm'
    jne .try_uptime
    cmp byte [si+6], 'i'
    jne .try_uptime
    cmp byte [si+7], ' '
    je .chk_h_whoami
    cmp byte [si+7], 0
    jne .try_uptime
    mov si, whoami_str
    call print_string
    jmp .cmd_done
.chk_h_whoami:
    lea si, [si+8]
    cmp word [si], '-h'
    jne .try_uptime
    cmp byte [si+2], 0
    jne .try_uptime
    mov si, h_whoami
    call print_string
    jmp .cmd_done

.try_uptime:
    mov si, [cmd_start]
    cmp dword [si], 'upti'
    jne .try_info
    cmp word [si+4], 'me'
    jne .try_info
    cmp byte [si+6], ' '
    je .chk_h_uptime
    cmp byte [si+6], 0
    jne .try_info
    call cmd_uptime
    jmp .cmd_done
.chk_h_uptime:
    lea si, [si+7]
    cmp word [si], '-h'
    jne .try_info
    cmp byte [si+2], 0
    jne .try_info
    mov si, h_uptime
    call print_string
    jmp .cmd_done

.try_info:
    mov si, [cmd_start]
    cmp dword [si], 'info'
    jne .try_hello
    cmp byte [si+4], ' '
    je .chk_h_info
    cmp byte [si+4], 0
    jne .try_hello
    call cmd_info
    jmp .cmd_done
.chk_h_info:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .try_hello
    cmp byte [si+2], 0
    jne .try_hello
    mov si, h_info
    call print_string
    jmp .cmd_done

.try_hello:
    mov si, [cmd_start]
    cmp dword [si], 'hell'
    jne .try_version
    cmp byte [si+4], 'o'
    jne .try_version
    cmp byte [si+5], ' '
    je .chk_h_hello
    cmp byte [si+5], 0
    jne .try_version
    mov si, hello_msg2
    call print_string
    jmp .cmd_done
.chk_h_hello:
    lea si, [si+6]
    cmp word [si], '-h'
    jne .try_version
    cmp byte [si+2], 0
    jne .try_version
    mov si, h_hello
    call print_string
    jmp .cmd_done

.try_version:
    mov si, [cmd_start]
    cmp dword [si], 'vers'
    jne .try_exit
    cmp byte [si+4], 'i'
    jne .try_exit
    cmp byte [si+5], 'o'
    jne .try_exit
    cmp byte [si+6], 'n'
    jne .try_exit
    cmp byte [si+7], ' '
    je .chk_h_version
    cmp byte [si+7], 0
    jne .try_exit
    call cmd_ver
    jmp .cmd_done
.chk_h_version:
    lea si, [si+8]
    cmp word [si], '-h'
    jne .try_exit
    cmp byte [si+2], 0
    jne .try_exit
    mov si, h_ver
    call print_string
    jmp .cmd_done

.try_exit:
    mov si, [cmd_start]
    cmp dword [si], 'exit'
    jne .unknown_cmd
    cmp byte [si+4], ' '
    je .chk_h_exit
    cmp byte [si+4], 0
    jne .unknown_cmd
    lidt [idt_zero]
    int 3
.chk_h_exit:
    lea si, [si+5]
    cmp word [si], '-h'
    jne .unknown_cmd
    cmp byte [si+2], 0
    jne .unknown_cmd
    mov si, h_exit
    call print_string
    jmp .cmd_done

.unknown_cmd:
    mov si, err_unknown
    call print_string

.cmd_done:
    mov word [input_len], 0
    call newline
    call print_prompt
    jmp .mainloop

; ============================================================
; Commands
; ============================================================

cmd_help:
    mov si, help_text
    call print_string
    ret

cmd_ver:
    mov si, ver_text
    call print_string
    ret

cmd_info:
    mov si, info_text
    call print_string
    ret

cmd_date:
    pusha
    mov ah, 0x04
    int 0x1A
    mov al, ch
    call print_hex_byte
    mov al, cl
    call print_hex_byte
    mov al, '-'
    mov ah, 0x0E
    int 0x10
    mov al, dh
    call print_hex_byte
    mov al, '-'
    mov ah, 0x0E
    int 0x10
    mov al, dl
    call print_hex_byte
    popa
    ret

cmd_time:
    pusha
    mov ah, 0x02
    int 0x1A
    mov al, ch
    call print_hex_byte
    mov al, ':'
    mov ah, 0x0E
    int 0x10
    mov al, cl
    call print_hex_byte
    mov al, ':'
    mov ah, 0x0E
    int 0x10
    mov al, dh
    call print_hex_byte
    popa
    ret

cmd_cpu:
    pusha
    mov eax, 0
    cpuid
    mov [cpu_vendor], ebx
    mov [cpu_vendor+4], edx
    mov [cpu_vendor+8], ecx
    mov byte [cpu_vendor+12], 0
    mov si, cpu_msg1
    call print_string
    mov si, cpu_vendor
    call print_string
    call newline
    mov eax, 1
    cpuid
    mov si, cpu_msg2
    call print_string
    shr eax, 4
    and al, 0x0F
    call print_number
    mov al, '.'
    mov ah, 0x0E
    int 0x10
    mov eax, 1
    cpuid
    shr eax, 8
    and al, 0x0F
    call print_number
    mov al, '.'
    mov ah, 0x0E
    int 0x10
    mov eax, 1
    cpuid
    and al, 0x0F
    call print_number
    call newline
    popa
    ret

cmd_mem:
    pusha
    mov si, mem_header
    call print_string
    mov di, 0x8000
    xor ebx, ebx
    xor bp, bp
.mem_loop:
    mov eax, 0xE820
    mov ecx, 24
    mov edx, 0x534D4150
    int 0x15
    cmp eax, 0x534D4150
    jne .mem_done
    inc bp
    mov ax, bp
    call print_number
    mov al, ':'
    mov ah, 0x0E
    int 0x10
    mov al, ' '
    int 0x10
    mov eax, [es:di+4]
    call print_hex32
    mov eax, [es:di]
    call print_hex32
    mov al, ' '
    int 0x10
    mov eax, [es:di+12]
    call print_hex32
    mov eax, [es:di+8]
    call print_hex32
    mov al, ' '
    int 0x10
    mov eax, [es:di+16]
    cmp eax, 1
    je .mem_ok
    cmp eax, 2
    je .mem_rsv
    mov si, mem_other
    jmp .mem_p
.mem_ok:
    mov si, mem_usable
    jmp .mem_p
.mem_rsv:
    mov si, mem_reserved
.mem_p:
    call print_string
    call newline
    cmp ebx, 0
    je .mem_done
    jmp .mem_loop
.mem_done:
    popa
    ret

cmd_uptime:
    pusha
    xor ah, ah
    int 0x1A
    mov ax, dx
    mov dx, cx
    mov cx, 18
    xor bx, bx
    div cx
    mov bx, 60
    xor dx, dx
    div bx
    mov si, uptime_msg
    call print_string
    call print_number
    mov si, uptime_sec
    call print_string
    xor ah, ah
    int 0x1A
    mov ax, dx
    mov cx, 18
    xor dx, dx
    div cx
    mov bx, 60
    xor dx, dx
    div bx
    mov ax, dx
    call print_number
    mov si, uptime_s2
    call print_string
    popa
    ret

; ---- VGA mode 13h ----
cmd_vga:
    pusha
    mov ax, 0x0013
    int 0x10
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 320*60
    mov al, 4
    rep stosb
    mov cx, 320*60
    mov al, 2
    rep stosb
    mov cx, 320*60
    mov al, 1
    rep stosb
    mov si, vga_msg
    mov ah, 0x0E
.vp:
    lodsb
    or al, al
    jz .vw
    int 0x10
    jmp .vp
.vw:
    mov ah, 0x00
    int 0x16
    mov ax, 0x0003
    int 0x10
    mov word [input_len], 0
    call clear_screen
    call draw_titlebar
    popa
    ret

; ---- Paint ----
cmd_paint:
    pusha
    mov ax, 0x0013
    int 0x10
    mov ax, 0xA000
    mov es, ax
    xor di, di
    mov cx, 64000
    xor al, al
    rep stosb
    mov word [px], 160
    mov word [py], 100
    mov byte [pcolor], 15
.pl:
    mov ah, 0x00
    int 0x16
    cmp ah, 0x48
    je .pu
    cmp ah, 0x50
    je .pd
    cmp ah, 0x4B
   je .plf
    cmp ah, 0x4D
    je .pr
    cmp al, ' '
    je .ppx
    cmp al, '1'
    jb .pe
    cmp al, '7'
    ja .pe
    sub al, '0'
    mov [pcolor], al
    jmp .pl
.pe:
    cmp al, 0x1B
    je .pex
    jmp .pl
.pu:
    cmp word [py], 4
    jbe .pl
    sub word [py], 2
    jmp .pl
.pd:
    cmp word [py], 195
    jae .pl
    add word [py], 2
    jmp .pl
.plf:
    cmp word [px], 4
    jbe .pl
    sub word [px], 2
    jmp .pl
.pr:
    cmp word [px], 315
    jae .pl
    add word [px], 2
    jmp .pl
.ppx:
    mov bx, [py]
    imul bx, 320
    add bx, [px]
    mov al, [pcolor]
    mov [es:bx], al
    jmp .pl
.pex:
    mov ax, 0x0003
    int 0x10
    mov word [input_len], 0
    call clear_screen
    call draw_titlebar
    popa
    ret

cmd_dot:
    pusha
    add si, 4
    call parse_number
    jc .de
    mov [px], ax
    cmp byte [si], ' '
    jne .de
    inc si
    call parse_number
    jc .de
    mov [py], ax
    push es
    mov bx, [py]
    imul bx, 320
    add bx, [px]
    mov ax, 0xA000
    mov es, ax
    mov al, [pcolor]
    mov [es:bx], al
    pop es
.de:
    popa
    ret

; ============================================================
; Filesystem Commands
; ============================================================

; ---- dir: list files ----
cmd_dir:
    pusha
    mov si, dir_hdr
    call print_string
    mov cx, [vfs_count]
    test cx, cx
    jz .de2
    xor bx, bx
.dl:
    push bx
    mov ax, bx
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov si, ax
    add si, vfs_entries
    ; entry type - skip if deleted (type == 0)
    cmp byte [si+16], 0
    je .ds
    pop bx
    push bx
    inc bx
    mov ax, bx
    call print_number
    mov al, '.'
    mov ah, 0x0E
    int 0x10
    mov al, ' '
    int 0x10
    pop bx
    push bx
    mov ax, bx
    dec ax
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov si, ax
    add si, vfs_entries
    mov cx, 16
.dn:
    lodsb
    test al, al
    jz .dn2
    mov ah, 0x0E
    int 0x10
    loop .dn
.dn2:
    mov al, ' '
    mov ah, 0x0E
    int 0x10
    int 0x10
    int 0x10
    ; type
    pop bx
    push bx
    mov ax, bx
    dec ax
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov si, ax
    add si, vfs_entries
    cmp byte [si+16], 2
    jne .df2
    mov si, dt_dir
    jmp .dp
.df2:
    mov si, dt_file
.dp:
    call print_string
    ; size
    pop bx
    push bx
    mov ax, bx
    dec ax
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov si, ax
    add si, vfs_entries
    mov ax, [si+18]
    call print_number
    mov si, dt_bytes
    call print_string
    call newline
    pop bx
    inc bx
    cmp bx, [vfs_count]
    jb .dl
    jmp .dd
.ds:
    pop bx
    inc bx
    cmp bx, [vfs_count]
    jb .dl
    jmp .dd
.de2:
    mov si, dir_empty
    call print_string
.dd:
    popa
    ret

; ---- type/cat: read file ----
cmd_type:
    pusha
    call vfs_find
    jc .tnf
    cmp byte [si+16], 0
    je .tnf
    ; read file data from disk
    mov ax, [si+20]          ; start sector
    test ax, ax
    jz .td
    mov cx, [si+18]          ; size
    test cx, cx
    jz .td
    ; Read sectors into sector_buf
    mov bx, sector_buf       ; ES:BX = buffer
    push ds
    pop es
    mov [tmp_sector], ax
    mov [tmp_size], cx
.tr_loop:
    cmp word [tmp_size], 0
    jz .td
    push cx
    mov ax, [tmp_sector]
    mov bx, sector_buf
    call read_sector
    ; Print sector contents up to size or null
    mov cx, 512
    mov si, sector_buf
.tr_char:
    cmp word [tmp_size], 0
    jz .tr_done
    lodsb
    test al, al
    jz .td
    cmp al, 0x1A            ; EOF marker
    jz .td
    mov ah, 0x0E
    push bx
    mov bh, 0
    int 0x10
    pop bx
    dec word [tmp_size]
    loop .tr_char
.tr_done:
    pop cx
    inc word [tmp_sector]
    jmp .tr_loop
.td:
    popa
    ret
.tnf:
    mov si, err_not_found
    call print_string
    popa
    ret

; ---- create: create empty file ----
cmd_create:
    pusha
    call vfs_add_entry
    jc .cfull
    mov byte [si+16], 1      ; type = file
    mov word [si+18], 0      ; size = 0
    mov word [si+20], 0      ; start_sector = 0
    mov dword [si+24], 0
    call vfs_save
    mov si, msg_created
    call print_string
    popa
    ret
.cfull:
    mov si, err_vfs_full
    call print_string
    popa
    ret

; ---- mkdir ----
cmd_mkdir:
    pusha
    call vfs_add_entry
    jc .mfull
    mov byte [si+16], 2      ; type = dir
    mov word [si+18], 0
    mov word [si+20], 0
    mov dword [si+24], 0
    call vfs_save
    mov si, msg_created
    call print_string
    popa
    ret
.mfull:
    mov si, err_vfs_full
    call print_string
    popa
    ret

; ---- del ----
cmd_del:
    pusha
    call vfs_find
    jc .dnf
    mov byte [si+16], 0      ; mark deleted
    call vfs_save
    mov si, msg_deleted
    call print_string
    popa
    ret
.dnf:
    mov si, err_not_found
    call print_string
    popa
    ret

; ---- edit: simple line editor ----
cmd_edit:
    pusha
    ; Find or create file
    call vfs_find
    jnc .efound
    ; File doesn't exist - create it
    mov di, [cmd_start]
    push di
    call vfs_add_entry
    pop di
    jc .eful
    mov byte [si+16], 1
    mov word [si+18], 0
    mov word [si+20], 0
    mov dword [si+24], 0
    mov [edit_entry], si
    jmp .estart
.efound:
    mov [edit_entry], si
    ; Load file content into edit buffer
    mov ax, [si+20]
    test ax, ax
    jz .estart
    mov cx, [si+18]
    test cx, cx
    jz .estart
    mov [edit_size], cx
    mov word [edit_sec], ax
    ; Read into edit_buf
    mov word [edit_pos], 0
.eld:
    cmp word [edit_size], 0
    jz .estart
    mov ax, [edit_sec]
    mov bx, edit_buf
    add bx, [edit_pos]
    call read_sector
    add word [edit_pos], 512
    dec word [edit_size]
    inc word [edit_sec]
    jmp .eld
.estart:
    ; Set edit_pos to end of existing content
    mov ax, [edit_entry]
    mov ax, [edit_entry]
    mov ax, [edit_pos]
    test ax, ax
    jnz .ealready
    mov word [edit_pos], 0
.ealready:
    ; Clear screen and show editor
    call clear_screen
    mov si, editor_hdr
    call print_string
    ; Show existing content
    mov si, edit_buf
    mov cx, [edit_entry]
    mov cx, [si]
    ; just print what we have
    mov si, edit_buf
    mov cx, [edit_pos]
    test cx, cx
    jz .einput
.eprint:
    lodsb
    mov ah, 0x0E
    push bx
    mov bh, 0
    int 0x10
    pop bx
    loop .eprint
.einput:
    ; Editor input loop
    mov ah, 0x00
    int 0x16
    cmp al, 0x1B            ; ESC = save and exit
    je .esave
    cmp al, 0x0D            ; Enter = newline
    je .eenter
    cmp al, 0x08            ; Backspace
    je .ebs
    cmp al, 0x20
    jb .einput
    ; Store character
    mov bx, [edit_pos]
    cmp bx, 4000            ; max buffer size
    jae .einput
    mov [edit_buf + bx], al
    inc word [edit_pos]
    ; Echo
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    jmp .einput
.eenter:
    mov bx, [edit_pos]
    cmp bx, 4000
    jae .einput
    mov byte [edit_buf + bx], 0x0D
    inc word [edit_pos]
    mov byte [edit_buf + bx + 1], 0x0A
    inc word [edit_pos]
    mov al, 0x0D
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    mov al, 0x0A
    int 0x10
    jmp .einput
.ebs:
    cmp word [edit_pos], 0
    jz .einput
    dec word [edit_pos]
    ; Check if previous was LF
    mov bx, [edit_pos]
    cmp byte [edit_buf + bx], 0x0A
    jne .ebs_single
    ; Remove CR+LF
    dec word [edit_pos]
.ebs_single:
    mov ah, 0x0E
    mov al, 0x08
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .einput
.esave:
    ; Save buffer to disk
    mov di, [edit_entry]
    cmp word [edit_pos], 0
    jne .esave_has_data
    ; Empty buffer - clear the entry
    mov word [di+18], 0      ; size = 0
    mov word [di+20], 0      ; start_sector = 0
    jmp .esave_done
.esave_has_data:
    ; Find a free sector for file data
    call vfs_find_free_sector
    jc .esave_done           ; no free sector
    mov [di+20], ax          ; start_sector = free sector
    ; Write buffer to disk starting at that sector
    mov [tmp_sector], ax
    mov word [edit_pos2], 0
.esec:
    mov ax, [edit_pos2]
    cmp ax, [edit_pos]
    jae .esec_done
    ; Copy 512 bytes from edit_buf to sector_buf
    push ds
    pop es
    mov si, edit_buf
    add si, [edit_pos2]
    mov di, sector_buf
    mov cx, 256
    rep movsw
    push ds
    pop es
    ; Write sector
    mov ax, [tmp_sector]
    mov bx, sector_buf
    call write_sector
    inc word [tmp_sector]
    add word [edit_pos2], 512
    jmp .esec
.esec_done:
    ; Update VFS entry size
    mov di, [edit_entry]
    mov ax, [edit_pos]
    mov [di+18], ax          ; size
.esave_done:
    call vfs_save
    ; Return to shell
    mov ax, 0x0003
    int 0x10
    call clear_screen
    call draw_titlebar
    mov si, msg_saved
    call print_string
    popa
    ret
.eful:
    mov si, err_vfs_full
    call print_string
    popa
    ret

; ============================================================
; Mouse
; ============================================================

mouse_enable:
    pusha
    ; Check if mouse driver exists
    mov ax, 0x0000
    int 0x33
    cmp ax, 0xFFFF
    jne .mno
    ; Show cursor
    mov ax, 0x0001
    int 0x33
    mov byte [mouse_on], 1
    ; Get initial position
    mov ax, 0x0003
    int 0x33
    shr cx, 3
    shr dx, 3
    mov [mouse_x], cx
    mov [mouse_y], dx
    ; Save char under cursor
    call mouse_read_char
    mov [mouse_save], al
    mov [mouse_save+1], ah
    ; Draw cursor
    call mouse_draw
    mov si, msg_mouse_on
    call print_string
    popa
    ret
.mno:
    mov si, err_no_mouse
    call print_string
    popa
    ret

mouse_disable:
    pusha
    ; Erase cursor
    call mouse_erase
    mov byte [mouse_on], 0
    ; Hide hardware cursor
    mov ax, 0x0002
    int 0x33
    mov si, msg_mouse_off
    call print_string
    popa
    ret

cmd_mouse_toggle:
    pusha
    cmp byte [mouse_on], 1
    je mouse_disable
    call mouse_enable
    popa
    ret

mouse_poll:
    pusha
    cmp byte [mouse_on], 0
    je .mpd
    ; Erase old cursor
    call mouse_erase
    ; Get position
    mov ax, 0x0003
    int 0x33
    shr cx, 3
    shr dx, 3
    cmp cx, 79
    jbe .mcx
    mov cx, 79
.mcx:
    cmp dx, 24
    jbe .mdx
    mov dx, 24
.mdx:
    mov [mouse_x], cx
    mov [mouse_y], dx
    ; Save char under cursor
    call mouse_read_char
    mov [mouse_save], al
    mov [mouse_save+1], ah
    ; Draw cursor
    call mouse_draw
.mpd:
    popa
    ret

mouse_draw:
    pusha
    ; Calculate VGA text address
    mov ax, [mouse_y]
    mov bx, 80
    mul bx
    add ax, [mouse_x]
    shl ax, 1
    mov bx, ax
    ; Write cursor character (block) with bright attribute
    mov byte [0xB8000 + bx], 0xDB
    mov byte [0xB8000 + bx + 1], 0x70
    popa
    ret

mouse_erase:
    pusha
    mov ax, [mouse_y]
    mov bx, 80
    mul bx
    add ax, [mouse_x]
    shl ax, 1
    mov bx, ax
    mov al, [mouse_save]
    mov ah, [mouse_save+1]
    mov [0xB8000 + bx], al
    mov [0xB8000 + bx + 1], ah
    popa
    ret

mouse_read_char:
    push bx
    mov ax, [mouse_y]
    mov bx, 80
    mul bx
    add ax, [mouse_x]
    shl ax, 1
    mov bx, ax
    mov al, [0xB8000 + bx]
    mov ah, [0xB8000 + bx + 1]
    pop bx
    ret

; ============================================================
; Disk I/O
; ============================================================

; LBA to CHS: AX=LBA -> CH=cylinder, CL=sector, DH=head
lba_to_chs:
    push ax
    push bx
    xor dx, dx
    mov bx, SPT
    div bx                  ; AX = LBA/SPT, DX = LBA%SPT
    inc dx
    mov cl, dl              ; CL = sector (1-based)
    xor dx, dx
    div word [hpc_var]      ; AX = cylinder, DX = head
    mov ch, al              ; CH = cylinder low 8 bits
    shl ah, 6
    or cl, ah               ; CL bits 7-6 = cylinder high 2 bits
    mov dh, dl              ; DH = head
    pop bx
    pop ax
    ret

; Read sector AX into ES:BX
read_sector:
    pusha
    mov [rba_save], bx
    call lba_to_chs
    mov ah, 0x02
    mov al, 1
    mov dl, DISK_DRIVE
    mov bx, [rba_save]
    int 0x13
    popa
    ret

; Write sector AX from ES:BX
write_sector:
    pusha
    mov [rba_save], bx
    call lba_to_chs
    mov ah, 0x03
    mov al, 1
    mov dl, DISK_DRIVE
    mov bx, [rba_save]
    int 0x13
    popa
    ret

; ============================================================
; VFS Functions
; ============================================================

vfs_init:
    pusha
    mov word [vfs_count], 0
    ; Create demo files
    mov si, demo_f1_name
    mov byte [demo_f1_name_end], 0
    call vfs_add_entry
    jc .vi_done
    mov byte [si+16], 1
    mov word [si+18], demo_f1_len
    mov word [si+20], VFS_DATA_START
    ; Write demo file to disk
    push si
    mov ax, VFS_DATA_START
    mov bx, demo_f1_data
    push ds
    pop es
    mov bx, demo_f1_data
    call write_sector
    pop si
    ; Create demo dir
    mov si, demo_d1_name
    call vfs_add_entry
    jc .vi_done
    mov byte [si+16], 2
    mov word [si+18], 0
    mov word [si+20], 0
.vi_done:
    call vfs_save
    popa
    ret

; Load VFS from disk
vfs_load:
    pusha
    mov ax, VFS_DIR_SECTOR
    mov bx, vfs_meta
    push ds
    pop es
    call read_sector
    ; Restore segment for string ops
    popa
    ret

; Save VFS to disk
vfs_save:
    pusha
    mov ax, VFS_DIR_SECTOR
    mov bx, vfs_meta
    push ds
    pop es
    call write_sector
    popa
    ret

; Find entry by name: SI=name -> SI=entry, CF=not found
vfs_find:
    push bx
    push cx
    push dx
    mov cx, [vfs_count]
    xor bx, bx
.vf:
    test cx, cx
    jz .vfnf
    push bx
    mov ax, bx
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov di, ax
    add di, vfs_entries
    pop bx
    push si
    push di
    mov cx, 16
.vfc:
    lodsb
    cmp al, [di]
    jne .vfm
    test al, al
    jz .vfok
    inc di
    loop .vfc
.vfok:
    pop di
    pop si
    mov si, di
    clc
    pop dx
    pop cx
    pop bx
    ret
.vfm:
    pop di
    pop si
    inc bx
    dec cx
    jmp .vf
.vfnf:
    stc
    pop dx
    pop cx
    pop bx
    ret

; Add entry: SI=name -> SI=entry, CF=full
vfs_add_entry:
    push bx
    push dx
    mov bx, [vfs_count]
    cmp bx, VFS_MAX_ENTRIES
    jae .vae_full
    mov ax, bx
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov di, ax
    add di, vfs_entries
    mov [vfs_tmp], di
    mov cx, 16
.van:
    lodsb
    test al, al
    jz .vand
    stosb
    loop .van
.vand:
    xor al, al
    rep stosb
    inc word [vfs_count]
    mov si, [vfs_tmp]
    clc
    pop dx
    pop bx
    ret
.vae_full:
    stc
    pop dx
    pop bx
    ret

; Find free sector for file data
vfs_find_free_sector:
    push bx
    push cx
    push di
    mov cx, VFS_DATA_START
.vffs:
    mov bx, 0
    mov ax, [vfs_count]
    test ax, ax
    jz .vffs_ok
.vffs_loop:
    push bx
    mov ax, bx
    mov dx, VFS_ENTRY_SIZE
    mul dx
    mov di, ax
    add di, vfs_entries
    pop bx
    cmp word [di+20], cx
    je .vffs_next
    inc bx
    cmp bx, [vfs_count]
    jb .vffs_loop
.vffs_ok:
    mov ax, cx
    pop di
    pop cx
    pop bx
    ret
.vffs_next:
    inc cx
    jmp .vffs

; ============================================================
; Utility functions
; ============================================================

skip_spaces:
    cmp byte [si], ' '
    jne .ssd
    inc si
    jmp skip_spaces
.ssd:
    ret

clear_screen:
    pusha
    mov ax, 0x0600
    mov bh, [bg_color]
    xor cx, cx
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    xor bh, bh
    xor dx, dx
    int 0x10
    popa
    ret

draw_titlebar:
    pusha
    mov ax, 0xB800
    mov es, ax
    xor di, di
    mov si, title_text
    mov ah, 0x1E
    mov al, ' '
    stosw
.dtl:
    lodsb
    or al, al
    jz .dtf
    mov ah, 0x1E
    stosw
    jmp .dtl
.dtf:
    mov al, ' '
    mov ah, 0x1E
    mov cx, 80
.dfl:
    stosw
    loop .dfl
    mov ah, 0x02
    xor bh, bh
    mov dh, 1
    xor dl, dl
    int 0x10
    popa
    ret

print_prompt:
    mov si, prompt_str
    call print_string
    ret

print_string:
    pusha
.ps:
    lodsb
    or al, al
    jz .pd
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    jmp .ps
.pd:
    popa
    ret

newline:
    pusha
    mov ah, 0x0E
    mov al, 0x0D
    int 0x10
    mov al, 0x0A
    int 0x10
    popa
    ret

print_hex_byte:
    push ax
    shr al, 4
    call .hd
    pop ax
    and al, 0x0F
    call .hd
    ret
.hd:
    cmp al, 10
    jb .hn
    add al, 'a'-10
    jmp .hp
.hn:
    add al, '0'
.hp:
    mov ah, 0x0E
    int 0x10
    ret

print_hex32:
    push eax
    shr eax, 24
    call print_hex_byte
    pop eax
    push eax
    shr eax, 16
    call print_hex_byte
    pop eax
    push eax
    shr eax, 8
    call print_hex_byte
    pop eax
    call print_hex_byte
    mov al, ' '
    mov ah, 0x0E
    int 0x10
    ret

print_number:
    pusha
    xor cx, cx
    mov bx, 10
.pn_div:
    xor dx, dx
    div bx
    push dx
    inc cx
    test ax, ax
    jnz .pn_div
.pn_out:
    pop dx
    add dl, '0'
    mov ah, 0x0E
    mov al, dl
    int 0x10
    loop .pn_out
    popa
    ret

parse_number:
    push bx
    push cx
    xor ax, ax
    xor cx, cx
.pn_d:
    mov bl, [si]
    cmp bl, '0'
    jb .pn_dn
    cmp bl, '9'
    ja .pn_dn
    mov bx, 10
    mul bx
    jc .pn_err
    mov bl, [si]
    sub bl, '0'
    xor bh, bh
    add ax, bx
    jc .pn_err
    inc si
    inc cx
    jmp .pn_d
.pn_dn:
    cmp cx, 0
    je .pn_err
    clc
    pop cx
    pop bx
    ret
.pn_err:
    stc
    pop cx
    pop bx
    ret

parse_hex_byte:
    push bx
    push cx
    xor al, al
    mov cx, 2
.ph:
    mov bl, [si]
    cmp bl, '0'
    jb .phe
    cmp bl, '9'
    jbe .phv
    cmp bl, 'A'
    jb .phe
    cmp bl, 'F'
    jbe .phu
    cmp bl, 'a'
    jb .phe
    cmp bl, 'f'
    ja .phe
    sub bl, 'a'-10
    jmp .pha
.phu:
    sub bl, 'A'-10
    jmp .pha
.phv:
    sub bl, '0'
.pha:
    shl al, 4
    or al, bl
    inc si
    loop .ph
    clc
    pop cx
    pop bx
    ret
.phe:
    stc
    pop cx
    pop bx
    ret

; ============================================================
; Data
; ============================================================

title_text     db " DemonCore v0.4 [BIOS Terminal] ", 0

welcome_msg:
    db "  Welcome to DemonCore v0.4!", 0x0D, 0x0A
    db "  'help' for cmds, '<cmd> -h' for help.", 0x0D, 0x0A
    db "  Persistent files via disk sectors.", 0x0D, 0x0A, 0
help_hint      db "  > help", 0
prompt_str     db "DemonCore> ", 0

help_text:
    db "  Commands:", 0x0D, 0x0A
    db "  help echo ver version cls clear date time info", 0x0D, 0x0A
    db "  mem cpu hostname whoami uptime color", 0x0D, 0x0A
    db "  dir ls type cat create edit del mkdir rd", 0x0D, 0x0A
    db "  mouse mouse on mouse off vga vga80 paint dot", 0x0D, 0x0A
    db "  halt reboot exit", 0x0D, 0x0A
    db "  Use <cmd> -h for help on any command.", 0x0D, 0x0A, 0

; ---- Help texts (compact) ----
h_help:     db "help - list all commands", 0x0D, 0x0A, 0
h_echo:     db "echo <text> - print text", 0x0D, 0x0A, 0
h_hello:    db "hello - print hello message", 0x0D, 0x0A, 0
h_ver:      db "ver - show version info", 0x0D, 0x0A, 0
h_cls:      db "cls - clear screen (Ctrl+L)", 0x0D, 0x0A, 0
h_date:     db "date - show current date", 0x0D, 0x0A, 0
h_time:     db "time - show current time", 0x0D, 0x0A, 0
h_info:     db "info - system information", 0x0D, 0x0A, 0
h_mem:      db "mem - memory map (E820)", 0x0D, 0x0A, 0
h_cpu:      db "cpu - CPU info (CPUID)", 0x0D, 0x0A, 0
h_color:    db "color XX - set screen color (hex)", 0x0D, 0x0A, 0
h_dir:      db "dir/ls - list files (persistent)", 0x0D, 0x0A, 0
h_type:     db "type/cat <file> - read file", 0x0D, 0x0A, 0
h_create:   db "create <file> - create empty file", 0x0D, 0x0A, 0
h_edit:     db "edit <file> - edit file (ESC=save)", 0x0D, 0x0A, 0
h_del:      db "del/rd <file> - delete file", 0x0D, 0x0A, 0
h_mkdir:    db "mkdir <name> - create directory", 0x0D, 0x0A, 0
h_rd:       db "rd/rmdir <name> - remove dir/file", 0x0D, 0x0A, 0
h_mouse:    db "mouse [on/off] - toggle mouse cursor", 0x0D, 0x0A, 0
h_vga:      db "vga - switch to VGA 320x200", 0x0D, 0x0A, 0
h_vga80:    db "vga80 - back to text mode", 0x0D, 0x0A, 0
h_paint:    db "paint - VGA paint (arrows/space/1-7/ESC)", 0x0D, 0x0A, 0
h_halt:     db "halt - stop CPU", 0x0D, 0x0A, 0
h_reboot:   db "reboot - restart system", 0x0D, 0x0A, 0
h_exit:     db "exit - same as reboot", 0x0D, 0x0A, 0
h_hostname: db "hostname - show computer name", 0x0D, 0x0A, 0
h_whoami:   db "whoami - show current user", 0x0D, 0x0A, 0
h_uptime:   db "uptime - show system uptime", 0x0D, 0x0A, 0

ver_text:
    db "  DemonCore v0.4 - Bare Metal x86 BIOS Terminal", 0x0D, 0x0A
    db "  License: GPL v2", 0x0D, 0x0A, 0

info_text:
    db "  DemonCore v0.4 | x86 16-bit real mode", 0x0D, 0x0A
    db "  Video: VGA text 80x25 / gfx 320x200", 0x0D, 0x0A
    db "  Disk: BIOS INT 0x13 | Input: BIOS INT 0x16", 0x0D, 0x0A
    db "  Mouse: INT 0x33 | VFS: Persistent (disk)", 0x0D, 0x0A, 0

hello_msg2     db "  Hello from bare metal! No OS needed.", 0x0D, 0x0A, 0
halt_msg       db "  CPU halted. Press reset.", 0x0D, 0x0A, 0
hostname_str   db "DemonCore", 0
whoami_str     db "root", 0

err_unknown    db "  Unknown command. Type 'help'.", 0x0D, 0x0A, 0
err_bad_color  db "  Bad hex color. Usage: color 1F", 0x0D, 0x0A, 0
err_not_found  db "  File not found.", 0x0D, 0x0A, 0
err_vfs_full   db "  VFS full (max 16 entries).", 0x0D, 0x0A, 0
err_no_mouse   db "  No mouse driver found.", 0x0D, 0x0A, 0

msg_created    db "  Created.", 0x0D, 0x0A, 0
msg_deleted    db "  Deleted.", 0x0D, 0x0A, 0
msg_saved      db "  File saved.", 0x0D, 0x0A, 0
msg_mouse_on   db "  Mouse cursor ON.", 0x0D, 0x0A, 0
msg_mouse_off  db "  Mouse cursor OFF.", 0x0D, 0x0A, 0

mem_header     db "  Memory map:", 0x0D, 0x0A, 0
mem_usable     db " Usable", 0
mem_reserved   db " Reserved", 0
mem_other      db " Other", 0

cpu_msg1       db "  CPU: ", 0
cpu_msg2       db "  Model: ", 0

dir_hdr        db "  #  Name             Type  Size", 0x0D, 0x0A
               db "  --- --------------- ----- ----", 0x0D, 0x0A, 0
dt_file        db "File", 0
dt_dir         db "Dir ", 0
dt_bytes       db " bytes", 0
dir_empty      db "  (empty)", 0x0D, 0x0A, 0

uptime_msg     db "  Uptime: ", 0
uptime_sec     db "m ", 0
uptime_s2      db "s", 0x0D, 0x0A, 0

vga_msg        db " VGA 320x200. Press any key to return.", 0
editor_hdr     db "  [EDITOR] Type text. ESC=save. Backspace=delete.", 0x0D, 0x0A, 0

; ---- Demo files ----
demo_f1_name   db "readme.txt", 0, 0, 0, 0, 0, 0
demo_f1_name_end db 0
demo_f1_data   db "Welcome to DemonCore!", 0x0D, 0x0A
               db "This OS runs without any underlying system.", 0x0D, 0x0A
               db "Files persist across reboots via disk sectors.", 0x0D, 0x0A, 0
demo_f1_len    equ 107
demo_d1_name   db "docs", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

idt_zero:
    dw 0
    dd 0

hpc_var        dw HPC

; ---- Variables ----
input_buf:     times 128 db 0
input_len:     dw 0
cmd_start:     dw 0
bg_color:      db 0x1F
mouse_on:      db 0
mouse_x:       dw 40
mouse_y:       dw 12
mouse_save:    dw 0
px:            dw 160
py:            dw 100
pcolor:        db 15
cpu_vendor:    times 13 db 0
tmp_sector:    dw 0
tmp_size:      dw 0
rba_save:      dw 0
edit_entry:    dw 0
edit_pos:      dw 0
edit_pos2:     dw 0
edit_sec:      dw 0
edit_size:     dw 0
vfs_tmp:       dw 0

; ---- VFS metadata sector (loaded from/saved to disk) ----
vfs_meta:
vfs_count:     dw 0
vfs_entries:   times (VFS_MAX_ENTRIES * VFS_ENTRY_SIZE) db 0

; ---- Buffers (must be at known addresses) ----
edit_buf       equ 0xC000
sector_buf     equ 0xD000

times 17920-($-$$) db 0
