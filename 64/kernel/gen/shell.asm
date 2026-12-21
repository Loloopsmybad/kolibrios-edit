; ============================================================
; 32-bit shell - uses only our own display driver API
; ============================================================

shell_run:
.loop:
    cli
    call mouse_task
    cmp byte [desktop_active], 0
    je .no_desktop
    call desktop_mouse
    cmp byte [desk_mode], 4
    jne .no_anim
    mov eax, [timer_ticks]
    and eax, 7
    jnz .no_anim
    call camera_frame_tick
.no_anim:
.no_desktop:
    sti
    call key_available
    jnz .have_key
    hlt                         ; woken by IRQ1 / IRQ12
    jmp .loop
.have_key:
    call key_get
    cmp byte [desktop_active], 0
    je .shell_key
    call desktop_key
    test al, al
    jnz .leave_desktop
    jmp .loop
.leave_desktop:
    call desktop_exit
    jmp .loop
.shell_key:
    cmp al, 0x11
    je .pageup
    cmp al, 0x12
    je .pagedown
    cmp dword [sb_view], 0
    je .normal_key
    call display_leave_view       ; any other key returns to the live screen
.normal_key:
    cmp al, 0x0D
    je .enter
    cmp al, 0x08
    je .backspace
    cmp al, 0x20
    jb .loop                    ; ignore other control codes
    call display_putc
    mov ebx, [input_len]
    cmp ebx, 127
    jae .loop
    mov [input_buf + ebx], al
    inc dword [input_len]
    jmp .loop
.pageup:
    call shell_pageup
    jmp .loop
.pagedown:
    call shell_pagedown
    jmp .loop
.backspace:
    cmp dword [input_len], 0
    je .loop
    dec dword [input_len]
    mov ebx, [input_len]
    mov byte [input_buf + ebx], 0      ; terminate the shortened line
    dec dword [text_col]               ; cursor sat after the deleted char
    call display_clear_current_cell
    jmp .loop
.enter:
    mov al, 0x0A
    call display_putc
    mov ebx, [input_len]
    mov byte [input_buf + ebx], 0
    call shell_parse
    mov dword [input_len], 0
    mov esi, prompt
    call display_puts
    jmp .loop

shell_pageup:
    pushad
    cmp dword [sb_count], 0
    je .done
    cmp dword [sb_view], 0
    jne .already
    call mouse_disable
.already:
    inc dword [sb_view]
    mov eax, [sb_count]
    cmp [sb_view], eax
    jbe .render
    mov [sb_view], eax
.render:
    call display_render_view
.done:
    popad
    ret

shell_pagedown:
    pushad
    cmp dword [sb_view], 0
    je .done
    dec dword [sb_view]
    cmp dword [sb_view], 0
    jne .render
    call display_leave_view
    jmp .done
.render:
    call display_render_view
.done:
    popad
    ret

shell_parse:
    pushad
    mov esi, input_buf
.skip:
    cmp byte [esi], ' '
    jne .found
    inc esi
    jmp .skip
.found:
    cmp byte [esi], 0
    je .done
    mov edi, esi
.token:
    cmp byte [edi], 0
    je .end
    cmp byte [edi], ' '
    je .end
    inc edi
    jmp .token
.end:
    cmp byte [edi], 0
    jne .has_args
    mov [shell_args], edi
    jmp .search
.has_args:
    mov byte [edi], 0
    inc edi
    mov [shell_args], edi
.search:
    mov esi, input_buf
    xor ebx, ebx
.next:
    mov eax, [cmd_table + ebx]
    test eax, eax
    jz .unknown
    mov edi, eax
    call str_equal
    jc .matched
    add ebx, 8
    jmp .next
.matched:
    mov esi, [shell_args]
    mov eax, [cmd_table + ebx + 4]
    call rax
    jmp .done
.unknown:
    mov esi, msg_unknown
    call display_puts
.done:
    popad
    ret

str_equal:
    pushad
.loop:
    mov al, [esi]
    cmp al, [edi]
    jne .no
    test al, al
    jz .yes
    inc esi
    inc edi
    jmp .loop
.yes:
    stc
    jmp .done
.no:
    clc
.done:
    popad
    ret

parse_hex_byte:
    ; ESI = hex string -> AL, CF on error
    push rbx
    xor ax, ax
.loop:
    mov bl, [esi]
    test bl, bl
    jz .ok
    cmp bl, '0'
    jb .err
    cmp bl, '9'
    jbe .digit
    cmp bl, 'A'
    jb .err
    cmp bl, 'F'
    ja .err
    sub bl, 'A' - 10
    jmp .have
.digit:
    sub bl, '0'
.have:
    shl al, 4
    or al, bl
    inc esi
    jmp .loop
.err:
    stc
    jmp .done
.ok:
    clc
.done:
    pop rbx
    ret

; ---- handlers ----

shell_help:
    pushad
    mov esi, help_text
    call display_puts
    popad
    ret

shell_clear:
    pushad
    call display_clear
    popad
    ret

shell_echo:
    pushad
    call display_puts
    call display_newline
    popad
    ret

shell_ver:
    pushad
    mov esi, ver_text
    call display_puts
    popad
    ret

shell_cpu:
    pushad
    xor eax, eax
    cpuid
    mov [cpu_buf + 0], ebx
    mov [cpu_buf + 4], edx
    mov [cpu_buf + 8], ecx
    mov byte [cpu_buf + 12], 0
    mov esi, cpu_label
    call display_puts
    mov esi, cpu_buf
    call display_puts
    call display_newline
    popad
    ret

shell_color:
    pushad
    call parse_hex_byte
    jc .bad
    call display_set_attr
    jmp .done
.bad:
    mov esi, msg_color_usage
    call display_puts
.done:
    popad
    ret

shell_mouse:
    pushad
    call skip_arg_spaces
    cmp word [esi], 'on'
    jne .try_off
    cmp byte [esi + 2], 0
    jne .bad
    call mouse_install
    mov esi, msg_mouse_on
    call display_puts
    jmp .done
.try_off:
    cmp word [esi], 'of'
    jne .bad
    cmp byte [esi + 2], 'f'
    jne .bad
    call mouse_disable
    mov esi, msg_mouse_off
    call display_puts
    jmp .done
.bad:
    mov esi, msg_mouse_usage
    call display_puts
.done:
    popad
    ret

shell_pos:
    pushad
    mov esi, pos_x
    call display_puts
    mov eax, [mouse_x]
    call display_put_hex16
    mov esi, pos_y
    call display_puts
    mov eax, [mouse_y]
    call display_put_hex16
    mov esi, pos_btn
    call display_puts
    xor eax, eax
    mov al, [mouse_buttons]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_key:
    pushad
    mov esi, key_label
    call display_puts
    xor eax, eax
    mov al, [last_scancode]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_box:
    pushad
    mov word [d_x1], 40
    mov word [d_y1], 64
    mov word [d_x2], 200
    mov word [d_y2], 160
    mov edi, 0x0000FFFF          ; yellow
    call display_rect
    popad
    ret

shell_sysdemo:
    pushad
    ; fn 14 - screen size
    mov eax, 14
    int 0x40
    mov [sys_demo_val], eax
    mov esi, sys_screen_label
    call display_puts
    mov eax, [sys_demo_val]
    shr eax, 16
    call display_put_hex16
    mov al, 'x'
    call display_putc
    mov eax, [sys_demo_val]
    and eax, 0xFFFF
    call display_put_hex16
    call display_newline
    ; fn 37 - mouse position
    mov eax, 37
    xor ebx, ebx
    int 0x40
    mov [sys_demo_val], eax
    mov esi, sys_mouse_label
    call display_puts
    mov eax, [sys_demo_val]
    shr eax, 16
    call display_put_hex16
    mov al, ','
    call display_putc
    mov eax, [sys_demo_val]
    and eax, 0xFFFF
    call display_put_hex16
    call display_newline
    ; fn 1 - put a red pixel at (400,300)
    mov eax, 1
    mov ebx, 400
    mov ecx, 300
    mov edx, 0x00FF0000
    int 0x40
    mov esi, sys_ok
    call display_puts
    call display_newline
    popad
    ret

shell_desktop:
    pushad
    mov byte [desktop_active], 1
    mov byte [desk_btn_old], 0
    call desktop_draw
    popad
    ret

shell_usbinfo:
    pushad
    call pci_scan_xhci
    cmp dword [xhci_found], 0
    je .none
    mov esi, usb_label
    call display_puts
    mov eax, [xhci_bus]
    call display_put_hex8
    mov al, ':'
    call display_putc
    mov eax, [xhci_dev]
    call display_put_hex8
    mov al, ':'
    call display_putc
    mov eax, [xhci_fn]
    call display_put_hex8
    mov esi, usb_bar_label
    call display_puts
    mov eax, [xhci_bar]
    shr eax, 16
    call display_put_hex16
    mov eax, [xhci_bar]
    and eax, 0xFFFF
    call display_put_hex16
    call display_newline
    jmp .done
.none:
    mov esi, usb_none
    call display_puts
    call display_newline
.done:
    popad
    ret

shell_usbinit:
    pushad
    call usb_init_xhci
    cmp dword [xhci_ready], 0
    je .fail
    mov esi, usb_ready
    call display_puts
    mov eax, [xhci_mmio]
    shr eax, 16
    call display_put_hex16
    mov eax, [xhci_mmio]
    and eax, 0xFFFF
    call display_put_hex16
    mov esi, usb_caps
    call display_puts
    mov eax, [xhci_caps]
    call display_put_hex8
    call display_newline
    jmp .done
.fail:
    mov esi, usb_fail
    call display_puts
    call display_newline
.done:
    popad
    ret

shell_usbslot:
    pushad
    call xhci_enable_slot
    mov esi, usb_slot_label
    call display_puts
    mov eax, [xhci_slot]
    call display_put_hex8
    mov esi, usb_cc_label
    call display_puts
    mov eax, [xhci_cc]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_usbaddr:
    pushad
    call xhci_address_device
    mov esi, usb_addr_label
    call display_puts
    mov eax, [xhci_cc]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_usbdev:
    pushad
    call xhci_get_desc
    mov esi, usb_desc_label
    call display_puts
    mov eax, [xhci_cc]
    call display_put_hex8
    mov esi, usb_vid_label
    call display_puts
    movzx eax, byte [DESC_BUF + 8]
    call display_put_hex8
    movzx eax, byte [DESC_BUF + 9]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_usbcfg:
    pushad
    call xhci_get_config
    mov esi, usb_cfg_label
    call display_puts
    mov eax, [xhci_cc]
    call display_put_hex8
    call xhci_count_uvc
    mov esi, usb_uvc_label
    call display_puts
    call display_put_hex8
    call display_newline
    popad
    ret

shell_uvcon:
    pushad
    call uvc_stream_on
    mov esi, uvc_on_label
    call display_puts
    mov eax, [uvc_cfg_cc]
    call display_put_hex8
    mov al, '/'
    call display_putc
    mov eax, [uvc_probe_cc]
    call display_put_hex8
    mov al, '/'
    call display_putc
    mov eax, [uvc_commit_cc]
    call display_put_hex8
    mov al, '/'
    call display_putc
    mov eax, [uvc_iface_cc]
    call display_put_hex8
    call display_newline
    popad
    ret

shell_camser:
    pushad
    mov dword [serial_active], 1
    mov dword [ser_state], 0
    mov dword [ser_ready], 0
    popad
    ret

shell_explorer:
    pushad
    call explorer_open
    popad
    ret

shell_video:
    pushad
    call video_play
    popad
    ret

shell_smpinfo:
    pushad
    mov esi, smp_label
    call display_puts
    mov eax, [ap_running]
    call display_put_hex8
    mov esi, smp_ticks
    call display_puts
    mov eax, [ap_ticks]
    call display_put_hex16
    call display_newline
    popad
    ret

shell_reboot:
    mov al, 0xFE
    mov dx, 0x64
    out dx, al
    cli
.hlt:
    hlt
    jmp .hlt

shell_halt:
    mov esi, halt_msg
    call display_puts
    cli
.halt:
    hlt
    jmp .halt

skip_arg_spaces:
    cmp byte [esi], ' '
    jne .done
    inc esi
    jmp skip_arg_spaces
.done:
    ret

; ---- command table ----
name_help   db "help", 0
name_cls    db "cls", 0
name_clear  db "clear", 0
name_echo   db "echo", 0
name_ver    db "ver", 0
name_cpu    db "cpu", 0
name_color  db "color", 0
name_mouse  db "mouse", 0
name_pos    db "pos", 0
name_key    db "key", 0
name_box    db "box", 0
name_sysdemo db "sysdemo", 0
name_desktop db "desktop", 0
name_usbinfo db "usbinfo", 0
name_usbinit db "usbinit", 0
name_smpinfo db "smpinfo", 0
name_usbslot db "usbslot", 0
name_usbaddr db "usbaddr", 0
name_usbdev db "usbdev", 0
name_usbcfg db "usbcfg", 0
name_uvcon db "uvcon", 0
name_camser db "camser", 0
name_explorer db "explorer", 0
name_video db "video", 0
name_netinfo db "netinfo", 0
name_reboot db "reboot", 0
name_halt   db "halt", 0
name_exit   db "exit", 0

cmd_table:
    dd name_help,   shell_help
    dd name_cls,    shell_clear
    dd name_clear,  shell_clear
    dd name_echo,   shell_echo
    dd name_ver,    shell_ver
    dd name_cpu,    shell_cpu
    dd name_color,  shell_color
    dd name_mouse,  shell_mouse
    dd name_pos,    shell_pos
    dd name_key,    shell_key
    dd name_box,    shell_box
    dd name_sysdemo, shell_sysdemo
    dd name_desktop, shell_desktop
    dd name_usbinfo, shell_usbinfo
    dd name_usbinit, shell_usbinit
    dd name_smpinfo, shell_smpinfo
    dd name_usbslot, shell_usbslot
    dd name_usbaddr, shell_usbaddr
    dd name_usbdev, shell_usbdev
    dd name_usbcfg, shell_usbcfg
    dd name_uvcon, shell_uvcon
    dd name_camser, shell_camser
    dd name_explorer, shell_explorer
    dd name_video, shell_video
    dd name_netinfo, shell_netinfo
    dd name_reboot, shell_reboot
    dd name_halt,   shell_halt
    dd name_exit,   shell_halt
    dd 0, 0

; ---- text ----
msg_unknown    db "  Unknown command. Type 'help'.", 0
msg_color_usage db "  Usage: color XX (hex attribute)", 0
msg_mouse_usage db "  Usage: mouse on | mouse off", 0
msg_mouse_on   db "  Mouse enabled.", 0
msg_mouse_off  db "  Mouse disabled.", 0
pos_x          db "  X=", 0
pos_y          db " Y=", 0
pos_btn        db " Btn=", 0
key_label      db "  Last scancode=", 0
cpu_label      db "  CPU: ", 0
halt_msg       db "  CPU halted. Press reset.", 0
ver_text       db "  DemonCore 32-bit | native display + input drivers", 0
sys_screen_label db "  SYS screen=", 0
sys_mouse_label  db "  SYS mouse=", 0
sys_ok           db "  SYS OK (INT 0x40 pixel)", 0
sys_demo_val     dd 0
usb_label        db "  XHCI:", 0
usb_bar_label    db " BAR=0x", 0
usb_none         db "  No xHCI controller", 0
usb_ready        db "  XHCI READY mmio=0x", 0
usb_caps         db " caps=", 0
usb_fail         db "  XHCI init FAILED", 0
smp_label        db "  APs=", 0
smp_ticks        db " ticks0=", 0
usb_slot_label   db "  SLOT=", 0
usb_cc_label     db " CC=", 0
usb_addr_label   db "  ADDR CC=", 0
usb_desc_label   db "  DESC CC=", 0
usb_cfg_label    db "  CFG CC=", 0
usb_uvc_label    db " UVC=", 0
uvc_on_label     db "  UVC ON probe/commit/iface=", 0
usb_vid_label    db " VID=", 0
help_text:
    db "  help        show this list", 0x0A
    db "  clear/cls   clear the screen", 0x0A
    db "  echo <text> print text", 0x0A
    db "  ver         version info", 0x0A
    db "  cpu         CPUID vendor string", 0x0A
    db "  color XX    set text colour attribute (hex)", 0x0A
    db "  mouse on|off  toggle PS/2 cursor", 0x0A
    db "  pos         mouse position and buttons", 0x0A
    db "  key         last raw scancode", 0x0A
    db "  box         display-driver rectangle demo", 0x0A
    db "  sysdemo     KolibriOS-style INT 0x40 demo", 0x0A
    db "  desktop     graphical desktop (q/Esc to exit)", 0x0A
    db "  usbinfo     scan PCI for xHCI USB controller", 0x0A
    db "  usbinit     reset and start the xHCI controller", 0x0A
    db "  smpinfo     show running APs and work ticks", 0x0A
    db "  usbslot     allocate an xHCI device slot", 0x0A
    db "  usbaddr     address the USB device", 0x0A
    db "  usbdev      read device descriptor", 0x0A
    db "  usbcfg      read config, count UVC interfaces", 0x0A
    db "  uvcon       UVC probe/commit + stream on", 0x0A
    db "  camser      accept camera frames over COM1", 0x0A
    db "  explorer    FAT32 file explorer", 0x0A
    db "  video       play RGBA video", 0x0A
    db "  netinfo     network controller info", 0x0A
    db "  reboot      restart via keyboard controller", 0x0A
    db "  halt/exit   stop the CPU", 0x0A, 0

input_buf   times 128 db 0
input_len   dd 0
shell_args  dd 0
cpu_buf     times 13 db 0
