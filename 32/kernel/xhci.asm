; ============================================================
; xHCI controller bring-up - stage 2 of the real camera driver.
; Assigns PCI MMIO BAR, enables bus mastering, resets controller,
; sets DCBAAP / command ring / event ring, then starts it.
; MMIO is accessed with normal memory loads/stores (flat physical).
; ============================================================

XHCI_MMIO   equ 0xE0000000
DCBAAP_ADDR equ 0x30000           ; 64-byte aligned
CRCR_ADDR   equ 0x31000           ; 64-byte aligned
ERST_ADDR   equ 0x32000           ; 64-byte aligned
ERING_ADDR  equ 0x33000           ; 64-byte aligned

pci_cfg_read:
    ; EAX = config address, ECX = offset -> EAX = data
    push edx
    and eax, 0x00FFFF00
    or eax, ecx
    or eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    pop edx
    ret

pci_cfg_write:
    ; EAX = config address, ECX = offset, ESI = value
    push eax
    push edx
    and eax, 0x00FFFF00
    or eax, ecx
    or eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov eax, esi
    mov edx, 0x0CFC
    out dx, eax
    pop edx
    pop eax
    ret

xhci_addr:
    mov eax, [xhci_bus]
    shl eax, 16                    ; bus in bits 23..16
    mov ecx, [xhci_dev]
    shl ecx, 11                    ; device in bits 15..11
    or eax, ecx
    mov ecx, [xhci_fn]
    shl ecx, 8                     ; function in bits 10..8
    or eax, ecx
    ret

xhci_read32:
    ; EAX = MMIO offset -> EAX = value
    add eax, [xhci_mmio]
    mov eax, [eax]
    ret

xhci_write32:
    ; EAX = MMIO offset, ECX = value
    push edx
    add eax, [xhci_mmio]
    mov edx, eax
    mov [edx], ecx
    pop edx
    ret

usb_init_xhci:
    pushad
    call xhci_addr
    mov [xhci_cfg_addr], eax

    ; PCI command: enable memory space + bus mastering
    mov eax, [xhci_cfg_addr]
    mov ecx, 4
    call pci_cfg_read
    or eax, 0x00000006
    mov esi, eax
    mov eax, [xhci_cfg_addr]
    mov ecx, 4
    call pci_cfg_write

    ; assign 64-bit BAR0 if the BIOS left it unassigned
    mov eax, [xhci_cfg_addr]
    mov ecx, 0x10
    call pci_cfg_read
    cmp eax, 0xFFFFFFFF
    jne .bar_set
    mov esi, XHCI_MMIO
    mov eax, [xhci_cfg_addr]
    mov ecx, 0x10
    call pci_cfg_write
    mov esi, 0
    mov eax, [xhci_cfg_addr]
    mov ecx, 0x14
    call pci_cfg_write
.bar_set:
    mov eax, [xhci_cfg_addr]
    mov ecx, 0x10
    call pci_cfg_read
    and eax, 0xFFFFFFF0
    mov [xhci_mmio], eax
    cmp eax, 0xFFFFFFF0
    je .fail

    ; zero the data structures we own
    mov edi, DCBAAP_ADDR
    mov ecx, 256 / 4               ; DCBAAP
    xor eax, eax
    rep stosd
    mov edi, ERST_ADDR
    mov ecx, 16 / 4
    rep stosd
    mov dword [ERST_ADDR], ERING_ADDR
    mov dword [ERST_ADDR + 8], 256

    ; capability registers
    xor eax, eax
    call xhci_read32
    and eax, 0xFF
    mov [xhci_caps], eax
    mov eax, 4
    call xhci_read32
    mov [xhci_hcs1], eax
    mov eax, 0x10
    call xhci_read32
    mov [xhci_hcc1], eax
    mov eax, 0x14
    call xhci_read32
    mov [xhci_dboff], eax
    mov eax, 0x18
    call xhci_read32
    mov [xhci_rtsoff], eax
    mov eax, [xhci_caps]
    mov [xhci_op], eax

    ; halt then reset
    mov eax, [xhci_op]
    call xhci_read32
    and eax, 0xFFFFFFFE
    mov ecx, eax
    mov eax, [xhci_op]
    call xhci_write32
    mov eax, [xhci_op]
    call xhci_read32
    or eax, 0x00000002
    mov ecx, eax
    mov eax, [xhci_op]
    call xhci_write32
.reset_wait:
    mov eax, [xhci_op]
    call xhci_read32
    test eax, 0x00000002
    jnz .reset_wait

    ; DCBAAP (64-bit)
    mov eax, [xhci_op]
    add eax, 0x30
    mov ecx, DCBAAP_ADDR
    call xhci_write32
    mov eax, [xhci_op]
    add eax, 0x34
    xor ecx, ecx
    call xhci_write32

    ; command ring (64-bit base | RCS)
    mov eax, [xhci_op]
    add eax, 0x18
    mov ecx, CRCR_ADDR | 1
    call xhci_write32
    mov eax, [xhci_op]
    add eax, 0x1C
    xor ecx, ecx
    call xhci_write32

    ; event ring, interrupter 0
    mov eax, [xhci_rtsoff]
    add eax, 0x20
    mov [xhci_int0], eax
    mov eax, [xhci_int0]
    add eax, 0x08
    mov ecx, 1
    call xhci_write32
    mov eax, [xhci_int0]
    add eax, 0x10
    mov ecx, ERST_ADDR
    call xhci_write32
    mov eax, [xhci_int0]
    add eax, 0x14
    xor ecx, ecx
    call xhci_write32
    mov eax, [xhci_int0]
    add eax, 0x18
    mov ecx, ERING_ADDR
    call xhci_write32
    mov eax, [xhci_int0]
    add eax, 0x1C
    xor ecx, ecx
    call xhci_write32

    ; start controller
    mov eax, [xhci_op]
    call xhci_read32
    or eax, 0x00000001
    mov ecx, eax
    mov eax, [xhci_op]
    call xhci_write32
.run_wait:
    mov eax, [xhci_op]
    add eax, 4
    call xhci_read32
    test eax, 0x00000001           ; HCHALTED
    jnz .run_wait

    mov dword [xhci_ready], 1
    jmp .done
.fail:
    mov dword [xhci_ready], 0
.done:
    popad
    ret

xhci_cfg_addr dd 0
xhci_mmio     dd 0
xhci_caps     dd 0
xhci_hcs1     dd 0
xhci_hcc1     dd 0
xhci_dboff    dd 0
xhci_rtsoff   dd 0
xhci_op       dd 0
xhci_int0     dd 0
xhci_ready    dd 0
