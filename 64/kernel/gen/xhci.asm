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
DEV_CTX     equ 0x40000           ; 1024-byte device context
INPUT_CTX   equ 0x40400           ; 1024-byte input context
EP0_RING    equ 0x40800           ; 16 TRBs, link at end
DESC_BUF    equ 0x42000
CFG_BUF     equ 0x43000
UVC_BUF     equ 0x44000
ISO_RING    equ 0x46000
ISO_BUF     equ 0x47000
SERIAL_BUF  equ 0x48000

pci_cfg_read:
    ; EAX = config address, ECX = offset -> EAX = data
    push rdx
    and eax, 0x00FFFF00
    or eax, ecx
    or eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    pop rdx
    ret

pci_cfg_write:
    ; EAX = config address, ECX = offset, ESI = value
    push rax
    push rdx
    and eax, 0x00FFFF00
    or eax, ecx
    or eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov eax, esi
    mov edx, 0x0CFC
    out dx, eax
    pop rdx
    pop rax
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
    push rdx
    add eax, [xhci_mmio]
    mov edx, eax
    mov [edx], ecx
    pop rdx
    ret

usb_init_xhci:
    pushad
    call pci_scan_xhci
    cmp dword [xhci_found], 0
    je .fail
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
    je .bar_assign
    test eax, eax
    jnz .bar_set
.bar_assign:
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
    mov ecx, 0x02000000
.reset_wait:
    mov eax, [xhci_op]
    call xhci_read32
    test eax, 0x00000002
    jz .reset_done
    loop .reset_wait
.reset_done:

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
    mov ecx, ERST_ADDR               ; QEMU sets event-ring cycle itself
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
    mov ecx, 0x02000000
.run_wait:
    mov eax, [xhci_op]
    add eax, 4
    call xhci_read32
    test eax, 0x00000001           ; HCHALTED
    jz .run_done
    loop .run_wait
.run_done:

    mov dword [xhci_ready], 1
    jmp .done
.fail:
    mov dword [xhci_ready], 0
.done:
    popad
    ret

; ---- command/event processing ----
; ECX = wanted event type; returns EAX=1 if found, sets xhci_cc/xhci_evt_slot
xhci_wait_event:
    pushad
    mov [xhci_want], ecx
    mov dword [xhci_cc], 0xFFFFFFFF
    mov dword [xhci_evt_slot], 0
    mov dword [xhci_ev_retry], 16
.outer:
    mov edx, 256
    mov edi, ERING_ADDR
.scan:
    mov eax, [edi + 12]
    test eax, 1
    jz .next
    shr eax, 10
    and eax, 0x3F
    cmp eax, [xhci_want]
    jne .next
    mov eax, [edi + 8]
    shr eax, 24
    mov [xhci_cc], eax
    mov eax, [edi + 12]
    shr eax, 24
    and eax, 0xFF
    mov [xhci_evt_slot], eax
    ; clear the consumed event so later scans cannot see it again
    push rax
    mov eax, 0
    mov [edi], eax
    mov [edi + 4], eax
    mov [edi + 8], eax
    mov dword [edi + 12], 0
    pop rax
    lea ecx, [edi + 16]
    or ecx, 8                      ; EHB
    mov eax, [xhci_int0]
    add eax, 0x18
    call xhci_write32
    popad
    mov eax, 1
    ret
.next:
    add edi, 16
    dec edx
    jnz .scan
    dec dword [xhci_ev_retry]
    jnz .outer
    popad
    xor eax, eax
    ret

xhci_cmd_next dd CRCR_ADDR + 16
xhci_want     dd 0
xhci_evt_slot dd 0
xhci_retry    dd 0

xhci_enable_slot:
    pushad
    ; build Enable Slot TRB (type 9, cycle 1) at command ring head
    mov edi, CRCR_ADDR
    mov ecx, 4
    xor eax, eax
    rep stosd
    mov dword [CRCR_ADDR + 12], (9 << 10) | 1
    mov dword [xhci_cmd_next], CRCR_ADDR + 16
    ; ring doorbell for target 0 (command ring)
    mov eax, [xhci_dboff]
    xor ecx, ecx
    call xhci_write32
    mov ecx, 33
    call xhci_wait_event
    mov eax, [xhci_evt_slot]
    mov [xhci_slot], eax
.done:
    popad
    ret

xhci_address_device:
    pushad
    mov eax, [xhci_slot]
    test eax, eax
    jz .fail
    ; DCBAAP[slot] -> device context
    mov ecx, eax
    shl ecx, 3
    add ecx, DCBAAP_ADDR
    mov dword [ecx], DEV_CTX
    mov dword [ecx + 4], 0
    ; zero device + input contexts and EP0 ring
    mov edi, DEV_CTX
    mov ecx, (1024 + 1024 + 256) / 4
    xor eax, eax
    rep stosd
    ; input context control: A0=1 (slot), A1=1 (EP0)
    mov dword [INPUT_CTX], 0
    mov dword [INPUT_CTX + 4], 3
    ; input slot context (offset 32): 1 context entry
    mov dword [INPUT_CTX + 32], 1 << 27
    mov dword [INPUT_CTX + 36], 1 << 16    ; port number 1
    ; spec layout: slot context at +8, EP0 context at +40
    mov dword [INPUT_CTX + 8], 1 << 27
    mov dword [INPUT_CTX + 12], 1 << 16
    mov dword [INPUT_CTX + 40 + 4], (4 << 3) | (64 << 16)
    mov dword [INPUT_CTX + 40 + 8], EP0_RING | 1
    ; QEMU master layout: EP0 context at +64
    mov dword [INPUT_CTX + 64 + 4], (4 << 3) | (64 << 16)
    mov dword [INPUT_CTX + 64 + 8], EP0_RING | 1
    ; EP0 ring link TRB back to start with TC
    mov dword [EP0_RING + 15 * 16], EP0_RING
    mov dword [EP0_RING + 15 * 16 + 8], 0
    mov dword [EP0_RING + 15 * 16 + 12], (6 << 10) | 1 | (1 << 1)
    mov dword [xhci_retry], 8
.address_try:
    ; Address Device command (type 11) at the next free TRB
    mov edi, [xhci_cmd_next]
    mov dword [edi], INPUT_CTX
    mov dword [edi + 4], 0
    mov dword [edi + 8], 0
    mov eax, [xhci_slot]
    shl eax, 24
    or eax, (11 << 10) | 1                 ; Address Device (SET_ADDRESS)
    mov dword [edi + 12], eax              ; CR_ADDRESS_DEVICE
    add dword [xhci_cmd_next], 16
    mov eax, [xhci_dboff]
    xor ecx, ecx
    call xhci_write32
    mov ecx, 33
    call xhci_wait_event
    cmp dword [xhci_cc], 1
    je .adone
    mov ecx, 0x00010000                    ; short delay between retries
.delay:
    in al, 0x80
    loop .delay
    dec dword [xhci_retry]
    jnz .address_try
.adone:
    popad
    ret
.fail:
    mov dword [xhci_cc], 0xFFFFFFFE
    popad
    ret

xhci_get_desc:
    pushad
    ; clear descriptor buffer
    mov edi, DESC_BUF
    mov ecx, 32 / 4
    xor eax, eax
    rep stosd
    ; SETUP TRB: GET_DESCRIPTOR(Device), 8 bytes immediate
    mov dword [EP0_RING + 0], 0x01000680     ; 80 06 00 01 (GET_DESCRIPTOR Device)
    mov dword [EP0_RING + 4], 0x00120000     ; wIndex=0, wLength=18
    mov dword [EP0_RING + 8], 8              ; status: setup length 8
    mov dword [EP0_RING + 12], (2 << 10) | (1 << 6) | 1
    ; DATA TRB: IN, 18 bytes into DESC_BUF, IOC
    mov dword [EP0_RING + 16], DESC_BUF
    mov dword [EP0_RING + 20], 0
    mov dword [EP0_RING + 24], 18
    mov dword [EP0_RING + 28], (3 << 10) | (1 << 16) | (1 << 5) | 1
    ; STATUS TRB: OUT
    mov dword [EP0_RING + 32], 0
    mov dword [EP0_RING + 36], 0
    mov dword [EP0_RING + 40], 0
    mov dword [EP0_RING + 44], (4 << 10) | 1
    ; ring EP0 doorbell for slot 1
    mov eax, [xhci_dboff]
    add eax, 4                     ; slot 1 doorbell
    mov ecx, 1                     ; xHCI endpoint ID 1 = EP0
    call xhci_write32
    mov ecx, 32
    call xhci_wait_event
.gddone:
    popad
    ret

xhci_get_config:
    pushad
    mov edi, CFG_BUF
    mov ecx, 1024 / 4
    xor eax, eax
    rep stosd
    ; SETUP: GET_DESCRIPTOR(Configuration), index 0, length 255
    mov edi, [xhci_ep0_next]
    mov dword [edi], 0x02000680          ; GET_DESCRIPTOR(Configuration)
    mov dword [edi + 4], 0x02D90000      ; wIndex=0, wLength=729
    mov dword [edi + 8], 8
    mov dword [edi + 12], (2 << 10) | (1 << 6) | 1
    mov dword [edi + 16], CFG_BUF
    mov dword [edi + 20], 0
    mov dword [edi + 24], 729
    mov dword [edi + 28], (3 << 10) | (1 << 16) | (1 << 5) | 1
    mov dword [edi + 32], 0
    mov dword [edi + 36], 0
    mov dword [edi + 40], 0
    mov dword [edi + 44], (4 << 10) | 1
    add dword [xhci_ep0_next], 48
    mov eax, [xhci_dboff]
    add eax, 4
    mov ecx, 1
    call xhci_write32
    mov ecx, 32
    call xhci_wait_event
    popad
    ret

; enable isochronous IN endpoint 0x81 (xHCI endpoint ID 3) with alt-1 settings
uvc_iso_start:
    pushad
    ; clear input context and set A3 (EP3 context valid)
    mov edi, INPUT_CTX
    mov ecx, 1024 / 4
    xor eax, eax
    rep stosd
    mov dword [INPUT_CTX + 4], (1 << 3) | 1   ; slot context + EP3 context
    ; EP3 context at ictx+128 (32-byte contexts)
    mov dword [INPUT_CTX + 128], 1 << 16        ; interval=1 (microframes)
    mov dword [INPUT_CTX + 132], (5 << 3) | (3 << 1) | (192 << 16) ; isoch-IN, 3 retries, maxpkt 192
    mov dword [INPUT_CTX + 136], ISO_RING | 1    ; TR dequeue pointer | CCS
    mov dword [INPUT_CTX + 140], 0
    ; zero iso ring and add link TRB at index 15
    mov edi, ISO_RING
    mov ecx, 16 * 16 / 4
    xor eax, eax
    rep stosd
    mov dword [ISO_RING + 15*16], ISO_RING
    mov dword [ISO_RING + 15*16 + 12], (6 << 10) | (1 << 1) | 1
    ; Configure Endpoint command (type 12)
    mov eax, [xhci_slot]
    shl eax, 24
    or eax, (12 << 10) | 1
    mov edx, [xhci_cmd_next]
    mov dword [edx], INPUT_CTX
    mov dword [edx + 4], 0
    mov dword [edx + 8], 0
    mov dword [edx + 12], eax
    add dword [xhci_cmd_next], 16
    mov eax, [xhci_dboff]
    xor ecx, ecx
    call xhci_write32
    mov ecx, 33
    call xhci_wait_event
    ; arm first isoch TRB: 192-byte payload into ISO_BUF, IOC + SIA
    mov dword [ISO_RING], ISO_BUF
    mov dword [ISO_RING + 4], 0
    mov dword [ISO_RING + 8], 192
    mov dword [ISO_RING + 12], (5 << 10) | (1 << 5) | (1 << 31) | 1
    mov dword [iso_ring_next], ISO_RING + 16
    ; doorbell slot 1, endpoint ID 3
    mov eax, [xhci_dboff]
    add eax, 4
    mov ecx, 3
    call xhci_write32
    mov dword [iso_active], 1
    popad
    ret

iso_ring_next dd 0
iso_active    dd 0

; generalized control transfer; parameters in ctl_* variables
xhci_control:
    pushad
    mov edi, [xhci_ep0_next]
    ; SETUP TRB with 8 bytes immediate data
    mov eax, [ctl_packet]
    mov [edi], eax
    mov eax, [ctl_packet + 4]
    mov [edi + 4], eax
    mov dword [edi + 8], 8          ; SETUP TRB length is always 8
    mov dword [edi + 12], (2 << 10) | (1 << 6) | 1
    add edi, 16
    cmp dword [ctl_len], 0
    je .no_data
    mov eax, [ctl_buf]
    mov [edi], eax
    mov dword [edi + 4], 0
    mov eax, [ctl_len]
    mov [edi + 8], eax
    mov ecx, (3 << 10) | (1 << 5) | 1
    cmp dword [ctl_dir], 0
    je .data_dir
    or ecx, 1 << 16
.data_dir:
    mov [edi + 12], ecx
    add edi, 16
.no_data:
    ; STATUS TRB: OUT for IN transfers, IN for OUT transfers
    mov dword [edi], 0
    mov dword [edi + 4], 0
    mov dword [edi + 8], 0
    mov ecx, (4 << 10) | 1
    cmp dword [ctl_dir], 0
    je .status_dir
    or ecx, 1 << 16
.status_dir:
    mov [edi + 12], ecx
    add edi, 16
    mov [xhci_ep0_next], edi
    mov eax, [xhci_dboff]
    add eax, 4
    mov ecx, 1
    call xhci_write32
    mov ecx, 32
    call xhci_wait_event
    popad
    ret

ctl_packet dd 0, 0
ctl_buf    dd 0
ctl_len    dd 0
ctl_dir    dd 0

; GET_CUR(Probe) from the camera into UVC_BUF
uvc_get_cur:
    pushad
    mov edi, UVC_BUF
    mov ecx, 32 / 4
    xor eax, eax
    rep stosd
    mov dword [ctl_packet], 0x010081A1   ; GET_CUR, recipient interface
    mov dword [ctl_packet + 4], 0x001A0001
    mov dword [ctl_buf], UVC_BUF
    mov dword [ctl_len], 26
    mov dword [ctl_dir], 1
    call xhci_control
    popad
    ret

; SET_CONFIGURATION(1) - required before class/interface requests
usb_set_config:
    pushad
    mov dword [ctl_packet], 0x00010900     ; bm=0, bRequest=9, wValue=1
    mov dword [ctl_packet + 4], 0
    mov dword [ctl_len], 0
    mov dword [ctl_dir], 0
    call xhci_control
    popad
    ret

; UVC probe + commit + SET_INTERFACE(alt 1) on VideoStreaming interface
uvc_stream_on:
    pushad
    call usb_set_config
    mov eax, [xhci_cc]
    mov [uvc_cfg_cc], eax
    call uvc_get_cur                  ; start from the camera's own settings
    mov dword [ctl_dir], 0            ; SET_CUR is host-to-device
    mov byte [UVC_BUF + 2], 1         ; bFormatIndex
    mov byte [UVC_BUF + 3], 1         ; bFrameIndex
    mov dword [UVC_BUF + 4], 333333   ; dwFrameInterval ~30fps
    ; SET_CUR(Probe) on interface 1, 26-byte UVC 1.1 payload
    mov dword [ctl_packet], 0x01000121       ; SET_CUR Probe (wValue=0x0100)
    mov dword [ctl_packet + 4], 0x001A0001   ; wIndex=1 (VS interface), len=26
    mov dword [ctl_buf], UVC_BUF
    mov dword [ctl_len], 26
    mov dword [ctl_dir], 0
    call xhci_control
    mov eax, [xhci_cc]
    mov [uvc_probe_cc], eax
    mov ecx, 0x00020000
.uvc_delay:
    in al, 0x80
    loop .uvc_delay
    ; SET_CUR(Commit)
    mov dword [ctl_packet], 0x02000121       ; SET_CUR Commit (wValue=0x0200)
    call xhci_control
    mov eax, [xhci_cc]
    mov [uvc_commit_cc], eax
    ; SET_INTERFACE(1) starts streaming (camera LED should light)
    mov dword [ctl_packet], 0x00010B01       ; SET_INTERFACE alt=1 (wValue=1)
    mov dword [ctl_packet + 4], 0x00000001   ; wIndex=1, wLength=0
    mov dword [ctl_len], 0
    call xhci_control
    mov eax, [xhci_cc]
    mov [uvc_iface_cc], eax
    call uvc_iso_start
    popad
    ret

uvc_cfg_cc    dd 0
uvc_probe_cc  dd 0
uvc_commit_cc dd 0
uvc_iface_cc  dd 0

; count UVC interfaces in the configuration descriptor
; returns EAX = number of interfaces with class 0x0E
xhci_count_uvc:
    pushad
    xor ebx, ebx
    mov edi, CFG_BUF
    movzx ecx, word [CFG_BUF + 2]  ; wTotalLength
    cmp ecx, 9
    jb .done
    add ecx, CFG_BUF
.scan:
    cmp edi, ecx
    jae .done
    cmp byte [edi + 1], 4          ; interface descriptor
    jne .advance
    cmp byte [edi + 5], 0x0E       ; CC_VIDEO
    jne .advance
    inc ebx
.advance:
    movzx eax, byte [edi]          ; bLength
    add edi, eax
    jmp .scan
.done:
    mov [uvc_count], ebx
    popad
    mov eax, [uvc_count]
    ret

uvc_count      dd 0
xhci_ev_retry  dd 0
xhci_ep0_next  dd EP0_RING
xhci_slot      dd 0
xhci_cc        dd 0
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
