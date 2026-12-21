; ============================================================
; Minimal SMP: start application processors with INIT/SIPI.
; Each AP runs a work loop that increments its own tick counter.
; ============================================================

LAPIC_BASE   equ 0xFEE00000
AP_TRAMP     equ 0xB000           ; outside the kernel image
AP_JUMP_STUB equ 0xB100
AP_GDT_PTR   equ 0x36000
AP_GDT       equ 0x36008

smp_start:
    pushad
    mov dx, 0x03F8
    mov al, 'A'
    out dx, al
    ; APIC is enabled by firmware; just set the spurious vector.
    mov dword [LAPIC_BASE + 0xF0], 0x000001FF
    mov al, 'B'
    out dx, al

    ; Build a flat 4 GB GDT for the APs and a GDTR pointer.
    mov dword [AP_GDT_PTR], 0x00000017
    mov dword [AP_GDT_PTR + 4], AP_GDT
    mov edi, AP_GDT
    xor eax, eax
    mov ecx, 24 / 4
    rep stosd
    mov dword [AP_GDT + 8], 0x0000FFFF
    mov dword [AP_GDT + 12], 0x00CF9A00   ; flat code
    mov dword [AP_GDT + 16], 0x0000FFFF
    mov dword [AP_GDT + 20], 0x00CF9200   ; flat data

    ; Copy the 16-bit trampoline to its physical home.
    mov esi, ap_tramp
    mov edi, AP_TRAMP
    mov ecx, ap_tramp_end - ap_tramp
    rep movsb
    ; Far-jmp stub: EA <offset32> <selector16>
    mov byte [AP_JUMP_STUB], 0xEA
    mov dword [AP_JUMP_STUB + 1], ap_main
    mov word [AP_JUMP_STUB + 5], 0x0008
    mov al, 'G'
    out dx, al

    ; INIT IPI to all APs (physical destination 0xFF).
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x00004500
    mov al, 'I'
    out dx, al
    call smp_delay_long

    ; SIPI twice, vector 0xB -> 0xB000.
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x0000460B
    mov al, 'S'
    out dx, al
    call smp_delay
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x0000460B
    mov al, 'T'
    out dx, al
    call smp_delay
    call smp_delay_long
    mov al, 'Z'
    out dx, al
    popad
    ret

smp_delay:
    push ecx
    mov ecx, 0x30000
.d:
    in al, 0x80
    loop .d
    pop ecx
    ret
smp_delay_long:
    push ecx
    mov ecx, 0x200000
.d:
    in al, 0x80
    loop .d
    pop ecx
    ret

; ------------------------------------------------------------
; AP entry, 32-bit flat protected mode.
; IMPORTANT: interrupts stay OFF.  The APs have no IDT of their
; own yet, so `sti` + `hlt` double-faults and resets the machine.
; ------------------------------------------------------------
ap_main:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov dx, 0x03F8
    mov al, 'p'
    out dx, al
    ; per-CPU id from the LAPIC ID register (bits 31:24)
    mov eax, [LAPIC_BASE + 0x20]
    shr eax, 24
    and eax, 0xFF
    mov ebx, eax
    cmp ebx, 8
    jae .halt
    shl ebx, 12
    mov esp, 0x80000
    sub esp, ebx
    inc dword [ap_running]
    mov al, 'r'
    out dx, al
.ap_loop:
    ; keep interrupts disabled; busy-wait is fine for this test
    mov eax, ebx
    shr eax, 12                    ; id
    shl eax, 2                     ; *4 byte index
    inc dword [ap_ticks + eax]
    pause
    jmp .ap_loop
.halt:
    cli
.hang:
    hlt
    jmp .hang

bits 16
ap_tramp:
    cli
    xor ax, ax
    mov ds, ax
    mov ax, 0x3000
    mov ds, ax
    lgdt [0x6000]                  ; physical 0x36000 (DS=0x3000)
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:AP_JUMP_STUB          ; far jump into 32-bit stub
ap_tramp_end:
bits 32

ap_running dd 0
ap_ticks   times 8 dd 0
