; Raw grayscale video player with on-disk header.
;   VIDEO_LBA     : frame_count (dd), inter-frame delay (dd)
;   VIDEO_LBA + 1 : 320x240 grey frames, 150 sectors each (1:1 on screen).
; Also exposes a desktop mode (5) so the VIDEO icon can launch it in a
; window drawn above the other desktop windows.

VIDEO_LBA     equ 8500
VIDEO_W       equ 320
VIDEO_H       equ 240
VIDEO_FRAME   equ VIDEO_W * VIDEO_H     ; 76800 = 150 sectors
VIDEO_SECTORS equ 150
VIDEO_BUF     equ 0x52000

; ---------------------------------------------------------------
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

; ---------------------------------------------------------------
video_draw:
    pushad
    mov esi, VIDEO_BUF
    xor ebx, ebx                    ; row
.row:
    xor ebp, ebp                    ; col
.col:
    mov eax, ebx
    imul eax, VIDEO_W
    add eax, ebp
    movzx eax, byte [esi + eax]
    mov ecx, eax
    shl eax, 16
    mov edx, ecx
    shl edx, 8
    or eax, edx
    or eax, ecx                     ; grey in R=G=B
    mov [v_color], eax

    mov ecx, ebp
    add ecx, VID_X
    mov edx, ebx
    add edx, VID_Y
    mov eax, [v_color]
    call display_putpixel

    inc ebp
    cmp ebp, VIDEO_W
    jb .col
    inc ebx
    cmp ebx, VIDEO_H
    jb .row
    popad
    ret

; ---------------------------------------------------------------
; Desktop app (mode 5): draws a titled window LAST so it is on top,
; plays the file, then returns to the plain desktop.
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
    ; frame around the 320x240 video area at (VID_X, VID_Y)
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
v_color      dd 0
video_title  db "VIDEO - output.mp4", 0
