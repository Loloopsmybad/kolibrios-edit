; Raw grayscale video player: 8 frames of 160x120 at VIDEO_LBA.
; Each frame is padded to 38 sectors so frame N starts at LBA + N*38.

VIDEO_LBA      equ 8500
VIDEO_FRAME    equ 160*120
VIDEO_SECTORS  equ 38
VIDEO_BUF      equ 0x52000

video_play:
    pushad
    mov dword [video_frame], 0
.loop:
    mov eax, [video_frame]
    cmp eax, 8
    jae .done
    ; LBA = VIDEO_LBA + frame*38, read 38 sectors
    mov eax, [video_frame]
    imul eax, VIDEO_SECTORS
    add eax, VIDEO_LBA
    mov ecx, VIDEO_SECTORS
    mov edi, VIDEO_BUF
    call ata_read
    call video_draw
    inc dword [video_frame]
    jmp .loop
.done:
    popad
    ret

video_draw:
    pushad
    mov esi, VIDEO_BUF
    xor ebx, ebx                    ; row (0..119)
.row:
    xor ebp, ebp                    ; col (0..159)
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
    or eax, ecx                     ; EAX = grey in R=G=B
    mov [v_color], eax

    ; left pixel of the 2x2 pair
    mov ecx, ebp
    shl ecx, 1
    add ecx, VID_X
    mov edx, ebx
    shl edx, 1
    add edx, VID_Y
    mov eax, [v_color]
    call display_putpixel

    ; right pixel - set BOTH x and y again (display_putpixel clobbers EDX)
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

video_frame dd 0
v_color     dd 0
