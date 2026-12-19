; 32-bit PIT timer: IRQ0 -> INT 0x20, ~100 Hz.
; Drives GUI animation; shell uses HLT and wakes on this IRQ.

timer_init:
    pushad
    mov al, 0x36                   ; channel 0, rate generator, 16-bit
    out 0x43, al
    mov ax, 11932                  ; 1193182 / 11932 ≈ 100 Hz
    out 0x40, al
    mov al, ah
    out 0x40, al
    popad
    ret

timer_handler:
    pushad
    inc dword [timer_ticks]
    mov al, 0x20
    out 0x20, al
    popad
    iretd

timer_ticks dd 0
