; RGBA video player (64-bit stage).
;   VIDEO_LBA     : frame_count (dd), inter-frame delay (dd)
;   VIDEO_LBA + 1 : 320x240 RGBA frames, 600 sectors each.
; Frames are blitted with rep movsd (one row at a time) - no per-pixel work.
; The mouse cursor is restored after every frame so it stays visible.

VIDEO_LBA     equ 8500
VIDEO_W       equ 320
VIDEO_H       equ 240
VIDEO_FRAME   equ VIDEO_W * VIDEO_H * 4     ; 307200 = 600 sectors
VIDEO_SECTORS equ 600
VIDEO_BUF     equ 0x52000

video_play:
    pushad
    mov eax, VIDEO_LBA
    mov ecx, 1
    mov edi, VIDEO_BUF
    call ata_read
    mov eax, [VIDEO_BUF]
    mov [video_frames], eax
    mov eax, [VIDEO_BUF + 4]
    mov [video_delay], eax
    mov dword [video_frame], 0
.loop:
    mov eax, [video_frame]
    cmp eax, [video_frames]
    jae .done
    mov eax, [video_frame]
    imul eax, VIDEO_SECTORS
    add eax, VIDEO_LBA + 1
    mov ecx, VIDEO_SECTORS
    mov edi, VIDEO_BUF
    call ata_read
    call video_draw
    mov ecx, [video_delay]
.delay:
    in al, 0x80
    loop .delay
    inc dword [video_frame]
    jmp .loop
.done:
    popad
    ret

video_draw:
    pushad
    mov dword [vd_src], VIDEO_BUF
    mov dword [vd_row], 0
.row:
    ; dest = fb + (VID_Y + row)*pitch + VID_X*4
    mov eax, [fb]
    mov edx, [vd_row]
    add edx, VID_Y
    movzx ecx, word [pitch]
    imul edx, ecx
    add eax, edx
    add eax, VID_X * 4
    mov edi, eax
    mov esi, [vd_src]
    mov ecx, VIDEO_W
    cld
    rep movsd
    add dword [vd_src], VIDEO_W * 4
    inc dword [vd_row]
    cmp dword [vd_row], VIDEO_H
    jb .row
    ; keep the pointer visible over the video
    call mouse_save_bg
    call mouse_draw_arrow
    popad
    ret

; desktop mode 5: window drawn last (on top), play, then return
video_desktop_open:
    mov byte [desk_mode], 5
    mov byte [desk_win], 1
    call desktop_draw
    call video_window
    call video_play
    mov byte [desk_mode], 1
    mov byte [desk_win], 0
    call desktop_draw
    ret

video_window:
    pushad
    mov eax, VID_X - 8
    mov ebx, VID_Y - 8
    mov ecx, VIDEO_W + 16
    mov edx, VIDEO_H + 24
    mov esi, 0x00F0F0F0
    call desktop_fill
    mov eax, VID_X - 8
    mov ebx, VID_Y - 8
    mov ecx, VIDEO_W + 16
    mov edx, 20
    mov esi, 0x00008080
    call desktop_fill
    mov eax, VID_X
    mov ebx, VID_Y - 4
    mov esi, video_title
    mov ecx, 0x00FFFFFF
    call desktop_text
    popad
    ret

video_frame  dd 0
video_frames dd 0
video_delay  dd 0
vd_src       dd 0
vd_row       dd 0
video_title  db "VIDEO - output.mp4 (RGBA)", 0
