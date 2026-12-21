; SMP startup following the KolibriOS apic.inc / kernel.asm pattern:
;   - program DFR/LDR and the spurious vector
;   - level-assert INIT IPI, poll delivery status, then deassert
;   - one SIPI per AP, poll delivery status, wait for ap_running
; Each AP runs a work loop that increments its own tick counter.

LAPIC_BASE   equ 0xFEE00000
AP_TRAMP     equ 0xB000
AP_JUMP_STUB equ 0xB100
AP_GDT_PTR   equ 0x36000
AP_GDT       equ 0x36008

smp_start:
    pushad
    ; --- LAPIC setup (KolibriOS LAPIC_init) ---
    mov eax, [LAPIC_BASE + 0xE0]           ; DFR
    or  eax, 0xF0000000                    ; flat destination mode
    mov [LAPIC_BASE + 0xE0], eax
    mov dword [LAPIC_BASE + 0xD0], 0x01000000 ; LDR
    mov eax, [LAPIC_BASE + 0xF0]           ; SVR
    or  eax, 0x1FF
    and eax, 0xFFFFFDFF
    mov [LAPIC_BASE + 0xF0], eax

    ; --- AP GDT + GDTR ---
    ; GDTR layout is: dw limit, dd base (not dd, dd).
    mov word [AP_GDT_PTR], 0x0017
    mov dword [AP_GDT_PTR + 2], AP_GDT
    mov edi, AP_GDT
    xor eax, eax
    mov ecx, 24 / 4
    rep stosd
    mov dword [AP_GDT + 8], 0x0000FFFF
    mov dword [AP_GDT + 12], 0x00CF9A00
    mov dword [AP_GDT + 16], 0x0000FFFF
    mov dword [AP_GDT + 20], 0x00CF9200

    ; --- copy 16-bit trampoline + far-jmp stub ---
    mov esi, ap_tramp
    mov edi, AP_TRAMP
    mov ecx, ap_tramp_end - ap_tramp
    rep movsb
    ; --- wake APs 1..3 (destination by APIC ID) ---
    mov ebx, 1
.wake_loop:
    cmp ebx, 4
    jae .wait_all
    mov eax, ebx
    shl eax, 24                            ; ICR high = APIC ID
    mov [LAPIC_BASE + 0x310], eax
    mov dword [LAPIC_BASE + 0x300], 0x0000C500 ; assert INIT (level)
    call apic_wait
    mov dword [LAPIC_BASE + 0x300], 0x00008500 ; deassert INIT
    call apic_wait
    ; SIPI vector 0xB -> 0xB000
    mov dword [LAPIC_BASE + 0x300], 0x0000460B
    call apic_wait
    inc ebx
    jmp .wake_loop
.wait_all:
    mov ecx, 0x200000
.wait:
    cmp dword [ap_running], 3
    jae .done
    in al, 0x80
    loop .wait
.done:
    popad
    ret

; Wait for the ICR delivery-status bit (bit 12) to clear.
apic_wait:
    push eax
    mov ecx, 0x10000
.poll:
    mov eax, [LAPIC_BASE + 0x300]
    test eax, 0x1000
    jz .done
    loop .poll
.done:
    pop eax
    ret

; ------------------------------------------------------------
ap_main:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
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
.ap_loop:
    mov eax, ebx
    shr eax, 12
    shl eax, 2
    inc dword [ap_ticks + eax]
    ; Yield between ticks: a tight loop on three APs starves the BSP under
    ; QEMU's TCG and breaks timing-sensitive shell/USB tests.
    mov ecx, 0x2000
.spin:
    dec ecx
    jnz .spin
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
    lgdt [0x6000]                  ; GDTR at physical 0x36000
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:ap_flat32
ap_flat32:
    bits 32
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    jmp ap_main
ap_tramp_end:
    bits 32

ap_running dd 0
ap_ticks   times 8 dd 0
