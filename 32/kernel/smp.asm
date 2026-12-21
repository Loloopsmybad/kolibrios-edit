; ============================================================
; Minimal SMP: start application processors with INIT/SIPI.
; Each AP runs a work loop that increments its own tick counter.
; ============================================================

LAPIC_BASE   equ 0xFEE00000
AP_TRAMP     equ 0xB000           ; outside the 68-sector kernel
AP_JUMP_STUB equ 0xB100
AP_GDT_PTR   equ 0x36000
AP_GDT       equ 0x36008

; x2APIC SMP startup via MSR writes (no LAPIC MMIO)

smp_start:
    pushad
    ; enable x2APIC + APIC via IA32_APIC_BASE (0x1B)
    ; APIC already enabled by firmware
    mov dword [LAPIC_BASE + 0xF0], 0x000001FF  ; SPIV

    ; GDTR + AP GDT
    mov dword [AP_GDT_PTR], 0x00000017
    mov dword [AP_GDT_PTR + 4], AP_GDT
    mov edi, AP_GDT
    xor eax, eax
    mov ecx, 24 / 4
    rep stosd
    mov dword [AP_GDT + 8], 0x0000FFFF
    mov dword [AP_GDT + 12], 0x00CF9A00
    mov dword [AP_GDT + 16], 0x0000FFFF
    mov dword [AP_GDT + 20], 0x00CF9200
    ; trampoline
    mov esi, ap_tramp
    mov edi, AP_TRAMP
    mov ecx, ap_tramp_end - ap_tramp
    rep movsb
    mov byte [AP_JUMP_STUB], 0xEA
    mov dword [AP_JUMP_STUB + 1], ap_main
    mov word [AP_JUMP_STUB + 5], 0x0008

    ; INIT IPI via x2APIC ICR MSR 0x830: dest 0xFF (all)
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x00004500
    call smp_delay_long
    ; SIPI vector 0xB -> 0xB000, twice
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x0000460B
    call smp_delay
    mov dword [LAPIC_BASE + 0x310], 0x000000FF
    mov dword [LAPIC_BASE + 0x300], 0x0000460B
    call smp_delay
    call smp_delay_long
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

ap_main:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    ; per-CPU stack from LAPIC ID
    mov eax, [LAPIC_BASE + 0x20]
    shr eax, 24                    ; xAPIC ID is bits 31..24
    and eax, 0xFF
    mov ebx, eax                   ; per-CPU id
    cmp ebx, 8
    jae .halt
    shl ebx, 12
    mov esp, 0x80000
    sub esp, ebx                   ; unique stack per AP
    inc dword [ap_running]
    sti
.ap_loop:
    mov eax, ebx
    shr eax, 12                    ; id back
    shl eax, 2
    inc dword [ap_ticks + eax]
    hlt
    jmp .ap_loop
.halt:
    cli
    hlt
    jmp .halt

bits 16
ap_tramp:
    cli
    xor ax, ax
    mov ds, ax
    mov ax, 0x3000
    mov ds, ax
    lgdt [0x6000]                  ; physical 0x36000
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:0xB100                ; stub at physical 0xB100
ap_tramp_end:
bits 32

apic_base_lo dd 0
apic_base_hi dd 0
ap_running dd 0
ap_id      dd 0
ap_ticks   times 8 dd 0
