; Raw grayscale video player with on-disk header.
;   VIDEO_LBA      : frame_count (dd), inter-frame delay (dd)
;   VIDEO_LBA + 1  : frames of 160x120 grey, each padded to 38 sectors.

VIDEO_LBA     equ 8500
VIDEO_FRAME   equ 160*120
VIDEO_SECTORS equ 38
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
    mov esi, VIDEO_BUF
    xor ebx, ebx
.row:
    xor ebp, ebp
.col:
    mov eax, ebx
    imul eax, 160
    add eax, ebp
    movzx eax, byte [esi + eax]
    mov ecx, eax
    shl eax, 16
    mov edx, ecx
    shl edx, 8
    or eax, edx
    or eax, ecx
    mov [v_color], eax
    mov ecx, ebp
    shl ecx, 1
    add ecx, VID_X
    mov edx, ebx
    shl edx, 1
    add edx, VID_Y
    mov eax, [v_color]
    call display_putpixel
    mov ecx, ebp
    shl ecx, 1
    add ecx, VID_X
    inc ecx
    mov edx, ebx
    shl edx, 1
    add edx, VID_Y
    mov eax, [v_color]
    call display_putpixel
    inc ebp
    cmp ebp, 160
    jb .col
    inc ebx
    cmp ebx, 120
    jb .row
    popad
    ret

video_frame  dd 0
video_frames dd 0
video_delay  dd 0
v_color      dd 0
