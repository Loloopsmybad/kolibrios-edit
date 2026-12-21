; ============================================================
; DemonCore 64-bit Intel e1000 (i8254x) Ethernet driver.
; Register values and init sequence follow KolibriOS's
; drivers/ethernet/i8254x.asm (GPL), itself based on BareMetal OS.
;
; Detects the PCI NIC, enables bus-master/MMIO, resets it, brings
; the link up, sets up RX/TX descriptor rings and enables them.
; MAC address and link state are exposed via the `netinfo` command.
; ============================================================

ETH_VENDOR    equ 0x8086

REG_CTRL      equ 0x0000
REG_STATUS    equ 0x0008
REG_ICR       equ 0x00C0
REG_ITR       equ 0x00C4
REG_IMS       equ 0x00D0
REG_IMC       equ 0x00D8
REG_RCTL      equ 0x0100
REG_TXCW      equ 0x0178
REG_TCTL      equ 0x0400
REG_TIPG      equ 0x0410
REG_PBA       equ 0x1000
REG_RDBAL     equ 0x2800
REG_RDBAH     equ 0x2804
REG_RDLEN     equ 0x2808
REG_RDH       equ 0x2810
REG_RDT       equ 0x2818
REG_RDTR      equ 0x2820
REG_RADV      equ 0x282C
REG_RSRPD     equ 0x2C00
REG_TDBAL     equ 0x3800
REG_TDBAH     equ 0x3804
REG_TDLEN     equ 0x3808
REG_TDH       equ 0x3810
REG_TDT       equ 0x3818
REG_RA        equ 0x5400
REG_EERD      equ 0x0014
REG_EECD      equ 0x0010

CTRL_RST      equ 1 << 24
CTRL_SLU      equ 1 << 6
CTRL_ASDE     equ 1 << 5
STATUS_LU     equ 1 << 1
RCTL_EN       equ 1 << 1
RCTL_BAM      equ 1 << 15
RCTL_SECRC    equ 1 << 26

RX_RING       equ 0x74000     ; 32 descriptors x 16 bytes
TX_RING       equ 0x75000
RX_BUFS       equ 0x76000
RX_COUNT      equ 32
TX_COUNT      equ 32
DESC_SIZE     equ 16

; ------------------------------------------------------------
net_init:
    pushad
    call net_detect
    cmp dword [net_mmio], 0
    je .done
    mov edx, [net_mmio]
    ; reset
    or dword [edx + REG_CTRL], CTRL_RST
.reset_wait:
    test dword [edx + REG_CTRL], CTRL_RST
    jnz .reset_wait
    ; mask interrupts
    mov dword [edx + REG_IMC], 0xFFFFFFFF
    mov eax, [edx + REG_ICR]
    mov dword [edx + REG_ITR], 0
    ; RX buffer 4KB
    mov dword [edx + REG_PBA], 0x00000004
    mov dword [edx + REG_RDTR], 0
    mov dword [edx + REG_TXCW], 0x00008060
    ; link up + auto-speed, clear reset/link-reset/VME/ILOS
    mov eax, [edx + REG_CTRL]
    or  eax, CTRL_SLU | CTRL_ASDE
    and eax, ~((1 << 3) | (1 << 7) | (1 << 30) | (1 << 31))
    mov [edx + REG_CTRL], eax
    ; clear multicast table array
    lea edi, [edx + 0x5200]
    xor eax, eax
    mov ecx, 4
    rep stosd
    ; RX ring
    mov edi, RX_RING
    mov ecx, RX_COUNT
.rx_setup:
    mov eax, RX_BUFS
    mov [edi], eax                 ; buffer address low
    mov dword [edi + 4], 0
    mov dword [edi + 8], 0         ; status = 0 (owned by hardware)
    mov dword [edi + 12], 0
    add edi, DESC_SIZE
    loop .rx_setup
    mov dword [edx + REG_RDBAL], RX_RING
    mov dword [edx + REG_RDBAH], 0
    mov dword [edx + REG_RDLEN], RX_COUNT * DESC_SIZE
    mov dword [edx + REG_RDH], 0
    mov dword [edx + REG_RDT], RX_COUNT - 1
    mov dword [edx + REG_RCTL], RCTL_BAM | RCTL_SECRC
    ; TX ring
    mov edi, TX_RING
    mov ecx, TX_COUNT * DESC_SIZE / 4
    xor eax, eax
    rep stosd
    mov dword [edx + REG_TDBAL], TX_RING
    mov dword [edx + REG_TDBAH], 0
    mov dword [edx + REG_TDLEN], TX_COUNT * DESC_SIZE
    mov dword [edx + REG_TDH], 0
    mov dword [edx + REG_TDT], 0
    mov dword [edx + REG_TCTL], 0x010400FA
    mov dword [edx + REG_TIPG], 0x0060200A
    ; enable RX
    or dword [edx + REG_RCTL], RCTL_EN
    ; read MAC from EEPROM
    call net_read_mac
    mov byte [net_ready], 1
.done:
    popad
    ret

; Scan PCI for an Intel Ethernet controller (class 0x020000).
net_detect:
    pushad
    mov dword [net_mmio], 0
    mov word [net_vendor], 0
    mov word [net_device], 0
    xor ebx, ebx
.bus:
    cmp ebx, 32
    jae .done
    xor ecx, ecx
.dev:
    cmp ecx, 32
    jae .next_bus
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or  eax, ecx
    or  eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov edx, 0x0CFC
    in  eax, dx
    cmp eax, 0xFFFFFFFF
    je .next_dev
    ; check class = 0x020000 (Ethernet)
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or  eax, ecx
    or  eax, 0x80000008
    out dx, eax
    mov edx, 0x0CFC
    in  eax, dx
    shr eax, 8
    and eax, 0xFFFFFF
    cmp eax, 0x020000
    jne .next_dev
    ; is it Intel?
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or  eax, ecx
    or  eax, 0x80000000
    out dx, eax
    mov edx, 0x0CFC
    in  eax, dx
    mov [net_tmp], eax
    and eax, 0xFFFF
    cmp ax, ETH_VENDOR
    jne .next_dev
    mov eax, [net_tmp]
    mov [net_vendor], ax
    shr eax, 16
    mov [net_device], ax
    ; enable bus master + memory space in command register
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or  eax, ecx
    or  eax, 0x80000004
    out dx, eax
    mov edx, 0x0CFC
    in  eax, dx
    or  eax, 0x00000006
    out dx, eax
    ; BAR0 (offset 0x10)
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or  eax, ecx
    or  eax, 0x80000010
    out dx, eax
    mov edx, 0x0CFC
    in  eax, dx
    and eax, 0xFFFFFFF0
    mov [net_mmio], eax
    jmp .done
.next_dev:
    inc ecx
    jmp .dev
.next_bus:
    inc ebx
    jmp .bus
.done:
    popad
    ret

; Read 6-byte MAC via EEPROM (word reads, little-endian byte order).
net_read_mac:
    pushad
    mov edx, [net_mmio]
    xor ebx, ebx
.byte:
    cmp ebx, 6
    jae .done
    mov eax, ebx
    shr eax, 1                     ; EEPROM word index
    shl eax, 8
    or  eax, 0x1                   ; read command + start
    mov [edx + REG_EERD], eax
.eerd_wait:
    test dword [edx + REG_EERD], (1 << 4)
    jnz .eerd_wait
    mov eax, [edx + REG_EERD]
    shr eax, 16                    ; data
    test ebx, 1
    jz .low
    shr eax, 8
.low:
    mov [net_mac + ebx], al
    inc ebx
    jmp .byte
.done:
    popad
    ret

; ------------------------------------------------------------
shell_netinfo:
    pushad
    mov esi, net_label
    call display_puts
    mov eax, [net_mmio]
    call display_put_hex8
    mov esi, net_mac_label
    call display_puts
    xor ebx, ebx
.mac:
    cmp ebx, 6
    jae .link
    movzx eax, byte [net_mac + ebx]
    call display_put_hex8
    inc ebx
    jmp .mac
.link:
    mov esi, net_link_label
    call display_puts
    mov edx, [net_mmio]
    mov eax, [edx + REG_STATUS]
    and eax, STATUS_LU
    call display_put_hex8
    call display_newline
    popad
    ret

net_mmio    dd 0
net_vendor  dw 0
net_device  dw 0
net_tmp     dd 0
net_ready   db 0
net_mac     db 0,0,0,0,0,0

net_label      db "  NET mmio=", 0
net_mac_label  db " mac=", 0
net_link_label db " link=", 0
