; ============================================================
; DemonCore 32-bit graphical desktop (our own software renderer)
; Wallpaper, panel, icons and a movable-looking window.
; Enter with `desktop`, leave with `q`, click with left mouse button.
; ============================================================

WALL    equ 0x00102040
STRIPE  equ 0x00183050
PANEL   equ 0x00406080
WHITE   equ 0x00FFFFFF
ICONC   equ 0x00C0C0C0
TITLEC  equ 0x00008080
BODYC   equ 0x00F0F0F0
REDC    equ 0x00FF0000

desktop_fill:
    ; EAX=x EBX=y ECX=w EDX=h ESI=colour
    pushad
    mov [dr_x], eax
    mov [dr_y], ebx
    mov [dr_w], ecx
    mov [dr_h], edx
    mov [dr_col], esi
    xor ebp, ebp
.dr_row:
    xor edi, edi
.dr_col:
    mov eax, [dr_col]
    mov ecx, [dr_x]
    add ecx, edi
    mov edx, [dr_y]
    add edx, ebp
    call display_putpixel
    inc edi
    mov eax, [dr_w]
    cmp edi, eax
    jb .dr_col
    inc ebp
    mov eax, [dr_h]
    cmp ebp, eax
    jb .dr_row
    popad
    ret

desktop_text:
    ; EAX=x EBX=y ESI=zero-terminated string, ECX=colour
    pushad
    mov [dt_x], eax
    mov [dt_y], ebx
    push qword [fg]
    mov [fg], ecx
.dt_loop:
    lodsb
    test al, al
    jz .dt_done
    mov ecx, [dt_x]
    mov edx, [dt_y]
    call display_glyph
    add dword [dt_x], 8
    jmp .dt_loop
.dt_done:
    pop qword [fg]
    popad
    ret

desktop_icon:
    ; EAX=x EBX=y, ESI=label pointer
    pushad
    mov [di_x], eax
    mov [di_y], ebx
    mov [di_label], esi
    mov eax, [di_x]
    mov ebx, [di_y]
    mov ecx, 40
    mov edx, 40
    mov esi, ICONC
    call desktop_fill
    ; white 1px border
    mov eax, [di_x]
    mov ebx, [di_y]
    mov ecx, 40
    mov edx, 1
    mov esi, WHITE
    call desktop_fill
    mov eax, [di_x]
    mov ebx, [di_y]
    add ebx, 39
    mov ecx, 40
    mov edx, 1
    mov esi, WHITE
    call desktop_fill
    mov eax, [di_x]
    mov ebx, [di_y]
    mov ecx, 1
    mov edx, 40
    mov esi, WHITE
    call desktop_fill
    mov eax, [di_x]
    add eax, 39
    mov ebx, [di_y]
    mov ecx, 1
    mov edx, 40
    mov esi, WHITE
    call desktop_fill
    mov eax, [di_x]
    mov ebx, [di_y]
    add ebx, 44
    mov esi, [di_label]
    mov ecx, WHITE
    call desktop_text
    popad
    ret

desktop_draw:
    pushad
    ; wallpaper with stripes
    mov eax, 0
    mov ebx, 0
    mov ecx, 800
    mov edx, 600
    mov esi, WALL
    call desktop_fill
    xor ebx, ebx
.wall_loop:
    mov eax, 0
    mov ecx, 800
    mov edx, 2
    mov esi, STRIPE
    call desktop_fill
    add ebx, 32
    cmp ebx, 576
    jb .wall_loop
    ; top panel and taskbar
    mov eax, 0
    mov ebx, 0
    mov ecx, 800
    mov edx, 24
    mov esi, PANEL
    call desktop_fill
    mov eax, 0
    mov ebx, 576
    mov ecx, 800
    mov edx, 24
    mov esi, PANEL
    call desktop_fill
    mov eax, 8
    mov ebx, 4
    mov esi, desk_title
    mov ecx, WHITE
    call desktop_text
    mov eax, 8
    mov ebx, 580
    mov esi, desk_task
    mov ecx, WHITE
    call desktop_text
    ; icons
    mov eax, 16
    mov ebx, 48
    mov esi, icon_sys
    call desktop_icon
    mov eax, 16
    mov ebx, 128
    mov esi, icon_txt
    call desktop_icon
    mov eax, 16
    mov ebx, 208
    mov esi, icon_cls
    call desktop_icon
    mov eax, 16
    mov ebx, 288
    mov esi, icon_cam
    call desktop_icon
    mov eax, 16
    mov ebx, 368
    mov esi, icon_vid
    call desktop_icon
    mov eax, 16
    mov ebx, 448
    mov esi, icon_expl
    call desktop_icon
    mov eax, 96
    mov ebx, 448
    mov esi, icon_edit
    call desktop_icon
    ; workspace indicator
    mov eax, 700
    mov ebx, 4
    mov esi, ws_label
    mov ecx, WHITE
    call desktop_text
    mov al, [workspace]
    add al, '1'
    mov [ws_digit], al
    mov eax, 780
    mov ebx, 4
    mov esi, ws_digit
    mov ecx, WHITE
    call desktop_text
    ; window
    cmp byte [desk_win], 0
    je .no_window
    cmp byte [desk_mode], 4
    jne .not_camera_draw
    call camera_draw
    jmp .no_window
.not_camera_draw:
    cmp byte [desk_mode], 6
    jne .not_expl_draw
    call explorer_draw
    jmp .no_window
.not_expl_draw:
    cmp byte [desk_mode], 7
    jne .generic_window
    call editor_draw
    jmp .no_window
.generic_window:
    mov eax, 220
    mov ebx, 80
    mov ecx, 380
    mov edx, 240
    mov esi, BODYC
    call desktop_fill
    mov eax, 220
    mov ebx, 80
    mov ecx, 380
    mov edx, 24
    mov esi, TITLEC
    call desktop_fill
    mov eax, 220
    mov ebx, 80
    mov ecx, 380
    mov edx, 1
    mov esi, WHITE
    call desktop_fill
    mov eax, 228
    mov ebx, 4
    add ebx, 80
    mov esi, desk_win_title
    mov ecx, WHITE
    call desktop_text
    mov eax, 576
    mov ebx, 82
    mov ecx, 20
    mov edx, 20
    mov esi, REDC
    call desktop_fill
    mov eax, 582
    mov ebx, 84
    mov esi, desk_x
    mov ecx, WHITE
    call desktop_text
    ; window body lines depend on selected icon
    cmp byte [desk_mode], 1
    je .mode_sys
    cmp byte [desk_mode], 2
    je .mode_txt
    mov esi, desk_line1
    jmp .body1
.mode_sys:
    mov esi, desk_sys1
    jmp .body1
.mode_txt:
    mov esi, desk_txt1
.body1:
    mov eax, 228
    mov ebx, 120
    mov ecx, 0x00000000
    call desktop_text
    mov eax, 228
    mov ebx, 140
    mov esi, desk_line2
    mov ecx, 0x00000000
    call desktop_text
.no_window:
    ; make the saved cursor background match the new desktop
    call mouse_save_bg
    call mouse_draw_arrow
    popad
    ret

desktop_mouse:
    pushad
    cmp byte [desk_mode], 4
    jne .not_camera
    call camera_mouse
    test al, al
    jnz .mouse_done
.not_camera:
    mov al, [mouse_buttons]
    and al, 1
    cmp al, [desk_btn_old]
    je .mouse_done
    mov [desk_btn_old], al
    test al, al
    jz .mouse_done                ; button released
    mov eax, [mouse_x]
    mov ebx, [mouse_y]
    ; close button?
    cmp eax, 576
    jb .not_close
    cmp eax, 596
    ja .not_close
    cmp ebx, 82
    jb .not_close
    cmp ebx, 102
    ja .not_close
    mov byte [desk_win], 0
    call desktop_draw
    jmp .mouse_done
.not_close:
    cmp ebx, 48
    jb .mouse_done
    cmp ebx, 488
    ja .mouse_done
    cmp eax, 16
    jb .mouse_done
    cmp eax, 56
    ja .mouse_done
    ; which icon row (rows start at y=48, spacing 80)
    mov eax, ebx
    sub eax, 48
    xor edx, edx
    mov ecx, 80
    div ecx
    inc eax
    cmp eax, 7
    ja .mouse_done
    mov [desk_mode], al
    mov byte [desk_win], 1
    cmp byte [desk_mode], 3
    jne .check_camera_icon
    mov byte [desk_win], 0
    jmp .mouse_redraw
.check_camera_icon:
    cmp byte [desk_mode], 4
    jne .check_video_icon
    call camera_open
    jmp .mouse_done
.check_video_icon:
    cmp byte [desk_mode], 5
    jne .check_expl_icon
    call video_desktop_open
    jmp .mouse_done
.check_expl_icon:
    cmp byte [desk_mode], 6
    jne .check_edit_icon
    call explorer_open
    jmp .mouse_done
.check_edit_icon:
    cmp byte [desk_mode], 7
    jne .mouse_redraw
    call editor_open
    jmp .mouse_done
.mouse_redraw:
    call desktop_draw
.mouse_done:
    popad
    ret

desktop_key:
    ; AL = key; returns AL=1 to exit desktop, 0 otherwise
    cmp byte [desk_mode], 4
    jne .not_cam_key
    call camera_key
    test al, al
    jz .cam_done
    cmp al, 2
    jne .cam_back
    call camera_close
    call desktop_exit
    jmp .cam_done
.cam_back:
    call camera_close
.cam_done:
    xor al, al
    ret
.not_cam_key:
    cmp byte [desk_mode], 6
    jne .not_expl_key
    call explorer_key
    xor al, al
    ret
.not_expl_key:
    cmp byte [desk_mode], 7
    jne .not_edit_key
    call editor_key
    xor al, al
    ret
.not_edit_key:
    cmp al, 0x1B                  ; Escape => leave desktop
    jmp desktop_quit
    cmp al, 'q'
    jmp desktop_quit
    cmp al, '1'
    je .ws1
    cmp al, '2'
    je .ws2
    cmp al, '3'
    je .ws3
    cmp al, '4'
    je .four
    cmp al, '5'
    je .five
    cmp al, '6'
    je .six
    cmp al, '7'
    je .seven
    xor al, al
    ret
.five:
    call video_desktop_open
    xor al, al
    ret
.four:
    call camera_open
    xor al, al
    ret
.six:
    call explorer_open
    xor al, al
    ret
.seven:
    call editor_open
    xor al, al
    ret
.ws1:
    xor al, al
    call desktop_switch_ws
    xor al, al
    ret
.ws2:
    mov al, 1
    call desktop_switch_ws
    xor al, al
    ret
.ws3:
    mov al, 2
    call desktop_switch_ws
    xor al, al
    ret

; Switch workspace (AL = 0..2); each workspace keeps its own app state.
desktop_switch_ws:
    cmp al, 3
    jae .done
    pushad
    movzx ebx, byte [workspace]
    mov dl, [desk_mode]
    mov [ws_save_mode + ebx], dl
    mov dl, [desk_win]
    mov [ws_save_win + ebx], dl
    mov [workspace], al
    movzx ebx, byte [workspace]
    mov dl, [ws_save_mode + ebx]
    mov [desk_mode], dl
    mov dl, [ws_save_win + ebx]
    mov [desk_win], dl
    call desktop_draw
    popad
.done:
    ret
desktop_quit:
    mov al, 1
    ret

desktop_exit:
    pushad
    mov byte [desktop_active], 0
    mov byte [desk_btn_old], 0
    call display_render_all
    mov esi, prompt
    call display_puts
    call mouse_save_bg
    call mouse_draw_arrow
    popad
    ret

desktop_active db 0
desk_win      db 1
desk_mode     db 1
desk_btn_old  db 0
workspace     db 0
ws_save_mode  db 1, 1, 1
ws_save_win   db 1, 0, 0
dr_x dd 0
dr_y dd 0
dr_w dd 0
dr_h dd 0
dr_col dd 0
dt_x dd 0
dt_y dd 0
di_x dd 0
di_y dd 0
di_label dd 0

desk_title     db "DemonCore Desktop  |  q=exit  1/2/3=windows", 0
desk_task      db "DC32", 0
desk_win_title db "DemonCore Window", 0
desk_x         db "x", 0
icon_sys       db "SYS", 0
icon_txt       db "TXT", 0
icon_cls       db "CLS", 0
icon_cam       db "CAM", 0
icon_vid       db "VIDEO", 0
icon_expl      db "FILES", 0
icon_edit      db "EDIT", 0
ws_label       db "WS", 0
ws_digit       db "1", 0
desk_line1     db "  KolibriOS-style GUI", 0
desk_line2     db "  Our own renderer + drivers", 0
desk_sys1      db "  800x600 32bpp VBE", 0
desk_txt1      db "  Text + scrollback ready", 0
