; ============================================================
; DemonCore Camera application (desktop mode 4).
;
; The video source is a software generator: it produces a live
; animated frame so the whole app pipeline (window, feed,
; settings, snapshot) is real and testable. A hardware UVC
; capture driver can replace camera_source_frame later.
; ============================================================

CAM_X    equ 200
CAM_Y    equ 50
CAM_W    equ 520
CAM_H    equ 390
VID_X    equ 208
VID_Y    equ 90
VID_W    equ 360
VID_H    equ 240

camera_open:
    mov byte [desk_mode], 4
    mov byte [desk_win], 1
    mov byte [camera_running], 1
    mov dword [cam_frame], 0
    call desktop_draw
    ret

camera_close:
    mov byte [desk_mode], 1
    mov byte [camera_running], 0
    call desktop_draw
    ret

; poll COM1 for a serial-framed camera frame: 0xA5 + 160*120 grayscale bytes
cam_serial_poll:
    cmp dword [serial_active], 0
    je .done
    mov ecx, 256
.byte_loop:
    mov dx, 0x03F8 + 5
    in al, dx
    test al, 1
    jz .done
    mov dx, 0x03F8
    in al, dx
    cmp dword [ser_state], 0
    jne .data_byte
    cmp al, 0xA5
    jne .next_byte
    mov dword [ser_state], 1
    mov dword [ser_idx], 0
    jmp .next_byte
.data_byte:
    mov ebx, [ser_idx]
    cmp ebx, 19200
    jae .frame_done
    mov [SERIAL_BUF + ebx], al
    inc ebx
    mov [ser_idx], ebx
    cmp ebx, 19200
    jb .next_byte
.frame_done:
    mov dword [ser_state], 0
    mov dword [ser_ready], 1
.next_byte:
    loop .byte_loop
.done:
    ret

camera_source_frame:
    ; Serial-fed frame first, then isochronous, then synthetic pattern.
    cmp dword [ser_ready], 0
    je .check_iso
    pushad
    mov dword [ser_ready], 0
    mov esi, SERIAL_BUF
    xor ebx, ebx                    ; row
.srow:
    xor ebp, ebp                    ; col
.scol:
    mov eax, ebx
    imul eax, 160
    add eax, ebp
    movzx eax, byte [esi + eax]
    mov ecx, eax
    shl eax, 16
    mov edx, ecx
    shl edx, 8
    or eax, edx
    or eax, ecx                     ; grayscale colour
    mov edi, ebp
    shl edi, 1
    add edi, VID_X                  ; px
    mov esi, ebx
    shl esi, 1
    add esi, VID_Y                  ; py
    push eax
    push ecx
    mov ecx, edi
    mov edx, esi
    call display_putpixel
    inc ecx
    call display_putpixel
    pop ecx
    pop eax
    push eax
    mov edx, esi
    inc edx
    mov ecx, edi
    call display_putpixel
    inc ecx
    call display_putpixel
    pop eax
    inc ebp
    cmp ebp, 160
    jb .scol
    inc ebx
    cmp ebx, 120
    jb .srow
    popad
    ret
.check_iso:
    cmp dword [iso_active], 0
    je .synthetic
    pushad
    mov esi, ISO_BUF
    mov edi, 0
.iso_pixel:
    cmp edi, 192
    jae .iso_done
    movzx eax, byte [esi + edi]
    mov ecx, eax
    shl eax, 16
    mov edx, ecx
    shl edx, 8
    or eax, edx
    or eax, ecx
    mov ecx, VID_X
    mov edx, VID_Y
    push eax
    mov eax, edi
    mov edx, 0
    mov ecx, 360
    div ecx
    add edx, VID_X
    mov ecx, edx
    pop eax
    mov edx, VID_Y
    call display_putpixel
    inc edi
    jmp .iso_pixel
.iso_done:
    popad
    ret
.synthetic:
    pushad
    ; moving white bar: bar_x = (frame*4) mod 320
    mov eax, [cam_frame]
    shl eax, 2
    xor edx, edx
    mov ecx, 320
    div ecx
    mov [cv_bar], edx
    mov dword [cv_y], 0
.cf_row:
    mov dword [cv_x], 0
.cf_col:
    ; colour = (x+frame)<<16 | (y*2)<<8 | frame*3
    mov eax, [cv_x]
    add eax, [cam_frame]
    and eax, 0xFF
    shl eax, 16
    mov ebx, [cv_y]
    shl ebx, 1
    and ebx, 0xFF
    shl ebx, 8
    or eax, ebx
    mov ecx, [cam_frame]
    imul ecx, 3
    and ecx, 0xFF
    or eax, ecx
    mov ecx, [cam_bright]
    imul ecx, 0x00010101
    add eax, ecx
    mov [cv_color], eax
    mov ecx, [cv_x]
    cmp ecx, [cv_bar]
    jb .cf_plot
    add ecx, 40
    cmp ecx, [cv_bar]
    ja .cf_plot
    mov ecx, [cv_y]
    cmp ecx, 100
    jb .cf_plot
    cmp ecx, 140
    ja .cf_plot
    mov dword [cv_color], 0x00FFFFFF
.cf_plot:
    mov eax, [cv_color]             ; colour
    mov ecx, [cv_x]
    add ecx, VID_X                  ; x
    mov edx, [cv_y]
    add edx, VID_Y                  ; y
    call display_putpixel
    movzx eax, byte [cam_step]
    add eax, [cv_x]
    mov [cv_x], eax
    cmp eax, VID_W
    jb .cf_col
    movzx eax, byte [cam_step]
    add eax, [cv_y]
    mov [cv_y], eax
    cmp eax, VID_H
    jb .cf_row
    cmp dword [cam_flash], 0
    je .cf_done
    dec dword [cam_flash]
    mov eax, VID_X
    mov ebx, VID_Y
    mov ecx, VID_W
    mov edx, VID_H
    mov esi, 0x00FFFFFF
    call desktop_fill
.cf_done:
    popad
    ret

camera_draw:
    ; Called by desktop_draw when desk_mode == 4.
    pushad
    mov eax, CAM_X
    mov ebx, CAM_Y
    mov ecx, CAM_W
    mov edx, CAM_H
    mov esi, 0x00101828
    call desktop_fill
    mov eax, CAM_X
    mov ebx, CAM_Y
    mov ecx, CAM_W
    mov edx, 2
    mov esi, 0x00FFFFFF
    call desktop_fill
    mov eax, CAM_X + 8
    mov ebx, CAM_Y + 6
    mov esi, cam_title
    mov ecx, 0x00FFFFFF
    call desktop_text
    cmp byte [camera_running], 0
    je .paused
    call camera_source_frame
    jmp .after_frame
.paused:
    mov eax, VID_X
    mov ebx, VID_Y
    mov ecx, VID_W
    mov edx, VID_H
    mov esi, 0x00000000
    call desktop_fill
.after_frame:
    ; status line
    mov eax, CAM_X + 8
    mov ebx, CAM_Y + 340
    mov esi, cam_status
    mov ecx, 0x00FFFFFF
    call desktop_text
    ; buttons
    mov eax, CAM_X + 8
    mov ebx, CAM_Y + 358
    mov ecx, 60
    mov edx, 22
    mov esi, 0x00008080
    call desktop_fill
    mov eax, CAM_X + 12
    mov ebx, CAM_Y + 362
    mov esi, cam_btn_run
    mov ecx, 0x00FFFFFF
    call desktop_text
    mov eax, CAM_X + 78
    mov ebx, CAM_Y + 358
    mov ecx, 60
    mov edx, 22
    mov esi, 0x00808000
    call desktop_fill
    mov eax, CAM_X + 82
    mov ebx, CAM_Y + 362
    mov esi, cam_btn_res
    mov ecx, 0x00FFFFFF
    call desktop_text
    mov eax, CAM_X + 148
    mov ebx, CAM_Y + 358
    mov ecx, 60
    mov edx, 22
    mov esi, 0x00800080
    call desktop_fill
    mov eax, CAM_X + 152
    mov ebx, CAM_Y + 362
    mov esi, cam_btn_brt
    mov ecx, 0x00FFFFFF
    call desktop_text
    mov eax, CAM_X + 218
    mov ebx, CAM_Y + 358
    mov ecx, 60
    mov edx, 22
    mov esi, 0x00808080
    call desktop_fill
    mov eax, CAM_X + 222
    mov ebx, CAM_Y + 362
    mov esi, cam_btn_snap
    mov ecx, 0x00FFFFFF
    call desktop_text
    popad
    ret

camera_toggle_run:
    xor byte [camera_running], 1
    call desktop_draw
    ret
camera_toggle_res:
    xor byte [cam_res], 1
    mov byte [cam_step], 1
    cmp byte [cam_res], 0
    jne .res_done
    mov byte [cam_step], 2
.res_done:
    call desktop_draw
    ret
camera_bright_up:
    cmp dword [cam_bright], 4
    jge .bright_done
    inc dword [cam_bright]
.bright_done:
    call desktop_draw
    ret
camera_bright_down:
    cmp dword [cam_bright], -4
    jle .bright_done
    dec dword [cam_bright]
.bright_done:
    call desktop_draw
    ret
camera_snapshot:
    mov dword [cam_flash], 4
    inc dword [cam_snaps]
    call desktop_draw
    ret

camera_key:
    ; AL = key; returns AL=1 to exit camera, 0 otherwise
    cmp al, 'o'
    je .run
    cmp al, 'r'
    je .res
    cmp al, '+'
    je .up
    cmp al, '='
    je .up
    cmp al, '-'
    je .down
    cmp al, 'p'
    je .snap
    cmp al, 'q'
    je .quit
    cmp al, 0x1B                  ; Escape => leave camera AND desktop
    je .quitall
    xor al, al
    ret
.run:
    call camera_toggle_run
    xor al, al
    ret
.res:
    call camera_toggle_res
    xor al, al
    ret
.up:
    call camera_bright_up
    xor al, al
    ret
.down:
    call camera_bright_down
    xor al, al
    ret
.snap:
    call camera_snapshot
    xor al, al
    ret
.quit:
    mov al, 1
    ret
.quitall:
    mov al, 2
    ret

camera_mouse:
    ; Returns AL=1 if a button was clicked, else 0.
    pushad
    xor al, al
    mov [cam_clicked], al
    mov al, [mouse_buttons]
    and al, 1
    cmp al, [cam_btn_old]
    je .done
    mov [cam_btn_old], al
    test al, al
    jz .done
    mov eax, [mouse_x]
    mov ebx, [mouse_y]
    cmp eax, CAM_X + 8
    jb .done
    cmp eax, CAM_X + 278
    ja .done
    cmp ebx, CAM_Y + 358
    jb .done
    cmp ebx, CAM_Y + 380
    ja .done
    ; which button (60px wide, 10px gaps)
    sub eax, CAM_X + 8
    xor edx, edx
    mov ecx, 70
    div ecx
    cmp eax, 3
    ja .done
    cmp eax, 0
    je .b_run
    cmp eax, 1
    je .b_res
    cmp eax, 2
    je .b_up
    jmp .b_snap
.b_run:
    call camera_toggle_run
    jmp .handled
.b_res:
    call camera_toggle_res
    jmp .handled
.b_up:
    call camera_bright_up
    jmp .handled
.b_snap:
    call camera_snapshot
.handled:
    mov byte [cam_clicked], 1
.done:
    popad
    mov al, [cam_clicked]
    ret

camera_frame_tick:
    call cam_serial_poll
    cmp byte [camera_running], 0
    je .done
    inc dword [cam_frame]
    call camera_source_frame
.done:
    ret

camera_running  db 1
cam_res         db 0
cam_step        db 1
cam_bright      dd 0
cam_frame       dd 0
cam_snaps       dd 0
cam_flash       dd 0
cam_btn_old     db 0
cam_clicked     db 0
cam_tick        dd 0
cv_x            dd 0
cv_y            dd 0
cv_bar          dd 0
cv_color        dd 0

serial_active dd 0
ser_state     dd 0
ser_idx       dd 0
ser_ready     dd 0

cam_title   db "Camera - LIVE", 0
cam_status  db "  o=run  r=res  +/-=bright  p=snap  q=back", 0
cam_btn_run db "RUN", 0
cam_btn_res db "RES", 0
cam_btn_brt db "BRT+", 0
cam_btn_snap db "SNAP", 0
