; Minimal PCI enumeration - stage 1 toward USB video.
; Finds the first xHCI controller (class 0x0C0330) and stores its BAR0.

pci_read:
    ; EAX = (bus<<8)|(dev<<3)|fn, ECX = config register offset
    push rdx
    and eax, 0x00FFFF00            ; keep bus/dev/fn, clear low byte
    or eax, ecx                    ; register offset
    or eax, 0x80000000             ; config-space enable
    mov edx, 0x0CF8
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    pop rdx
    ret

pci_scan_xhci:
    pushad
    mov dword [xhci_found], 0
    mov dword [xhci_bar], 0
    xor ebp, ebp                    ; bus
.next_bus:
    xor ebx, ebx                    ; dev
.next_dev:
    xor esi, esi                    ; fn
.next_fn:
    mov eax, ebp
    shl eax, 16                    ; bus in bits 23..16
    mov ecx, ebx
    shl ecx, 11                    ; device in bits 15..11
    or eax, ecx
    mov ecx, esi
    shl ecx, 8                     ; function in bits 10..8
    or eax, ecx
    mov ecx, 8                      ; class/subclass/progif/revision
    call pci_read
    shr eax, 8
    and eax, 0x00FFFFFF
    cmp eax, 0x000C0330             ; USB3 xHCI
    jne .next_fn_advance
    mov ecx, 0x10                   ; BAR0
    call pci_read
    mov [xhci_bar], eax
    mov [xhci_bus], ebp
    mov [xhci_dev], ebx
    mov [xhci_fn], esi
    mov dword [xhci_found], 1
    jmp .done
.next_fn_advance:
    inc esi
    cmp esi, 8
    jb .next_fn
    inc ebx
    cmp ebx, 32
    jb .next_dev
    inc ebp
    cmp ebp, 8
    jb .next_bus
.done:
    popad
    ret

xhci_found dd 0
xhci_bus   dd 0
xhci_dev   dd 0
xhci_fn    dd 0
xhci_bar   dd 0
