; ============================================================
; DemonCore GPU driver foundation (64-bit stage).
;
; Stage 1: enumerate PCI display controllers, identify virtio-gpu /
; QXL / Intel / AMD, map MMIO BAR0 and report capabilities.
; Stage 2: legacy virtio-gpu feature negotiation and control-queue
; setup so 2D resources can be created and attached to a scanout.
;
; Hardware video decode (virtio-gpu decode controls or native GPU
; decode engines) is a documented follow-up: it needs a full command
; buffer submission path, not just PCI discovery.
; ============================================================

VIRTIO_VENDOR   equ 0x1AF4
VIRTIO_GPU_DEV  equ 0x1040        ; legacy virtio-gpu PCI device id
VIRTIO_GPU_MOD  equ 0x1050        ; modern virtio-gpu PCI device id
QXL_DEVICE      equ 0x1100
INTEL_VENDOR    equ 0x8086
AMD_VENDOR      equ 0x1002

; legacy virtio-pci MMIO offsets (BAR0, 4-byte aligned)
VIRTIO_DEVFEAT  equ 0x08
VIRTIO_DRVFEAT  equ 0x20
VIRTIO_QSELECT  equ 0x0A
VIRTIO_QSIZE    equ 0x0C
VIRTIO_QPFN     equ 0x10
VIRTIO_STATUS   equ 0x12
VIRTIO_ISR      equ 0x13

; virtio-gpu feature bits we understand
VIRTIO_GPU_F_EDID     equ 1 << 0
VIRTIO_GPU_F_VIRGL    equ 1 << 1
VIRTIO_GPU_F_RESOURCE_3D equ 1 << 2
VIRTIO_GPU_F_RESOURCE_UUID equ 1 << 3

; control commands
VIRTIO_GPU_CMD_GET_DISPLAY_INFO equ 0x0100
VIRTIO_GPU_CMD_RESOURCE_CREATE_2D equ 0x0101
VIRTIO_GPU_CMD_SET_SCANOUT equ 0x0103
VIRTIO_GPU_CMD_RESOURCE_FLUSH equ 0x0104
VIRTIO_GPU_CMD_TRANSFER_TO_HOST_2D equ 0x0105

; ------------------------------------------------------------
gpu_init:
    pushad
    call gpu_detect
    cmp dword [gpu_mmio], 0
    je .done
    cmp word [gpu_vendor], VIRTIO_VENDOR
    jne .done
    call virtio_gpu_init
.done:
    popad
    ret

; Scan PCI config space for first display controller (class 0x03xxxx).
gpu_detect:
    pushad
    mov dword [gpu_mmio], 0
    mov word [gpu_vendor], 0
    mov word [gpu_device], 0
    mov byte [gpu_kind], 0
    mov ebx, 0
.scan_bus:
    cmp ebx, 32
    jae .done
    mov eax, ebx
    shl eax, 8                      ; bus << 8
    mov ecx, 0
.dev:
    cmp ecx, 32
    jae .next_bus
    ; PCI config address for bus/dev/fn 0, offset 0
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or eax, ecx
    or eax, 0x80000000
    mov edx, 0x0CF8
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    cmp eax, 0xFFFFFFFF
    je .next_dev
    ; vendor = low 16, device = high 16
    mov [gpu_tmp], eax
    and eax, 0xFFFF
    cmp ax, 0xFFFF
    je .next_dev
    ; read class code (offset 8, bits 31:16 = class:subclass)
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or eax, ecx
    or eax, 0x80000008
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    shr eax, 16
    and eax, 0xFF00
    cmp ax, 0x0300                  ; display controller
    jne .next_dev
    ; found one - save vendor/device
    mov eax, [gpu_tmp]
    mov [gpu_vendor], ax
    shr eax, 16
    mov [gpu_device], ax
    ; BAR0 at config offset 0x10
    mov edx, 0x0CF8
    mov eax, ebx
    shl eax, 8
    shl ecx, 3
    or eax, ecx
    or eax, 0x80000010
    out dx, eax
    mov edx, 0x0CFC
    in eax, dx
    and eax, 0xFFFFFFF0
    mov [gpu_mmio], eax
    ; classify
    mov ax, [gpu_vendor]
    cmp ax, VIRTIO_VENDOR
    je .virtio
    cmp ax, INTEL_VENDOR
    je .intel
    cmp ax, AMD_VENDOR
    je .amd
    mov byte [gpu_kind], 4          ; other display controller
    jmp .done
.virtio:
    mov byte [gpu_kind], 1
    jmp .done
.intel:
    mov byte [gpu_kind], 2
    jmp .done
.amd:
    mov byte [gpu_kind], 3
    jmp .done
.next_dev:
    inc ecx
    jmp .dev
.next_bus:
    inc ebx
    jmp .scan_bus
.done:
    popad
    ret

; Legacy virtio-gpu bring-up: ACK, negotiate features, set guest features,
; select control queue (queue 0) and program its PFN.
virtio_gpu_init:
    pushad
    mov edx, [gpu_mmio]
    ; ACK + DRIVER statuses
    mov al, 0x03                    ; ACKNOWLEDGE | DRIVER
    out dx, al                      ; 8-bit write to status? use byte store
    xor eax, eax
    ; read device features (32-bit MMIO)
    mov eax, [edx + VIRTIO_DEVFEAT]
    and eax, VIRTIO_GPU_F_VIRGL | VIRTIO_GPU_F_EDID
    mov [edx + VIRTIO_DRVFEAT], eax
    ; status DRIVER_OK
    mov byte [edx + VIRTIO_STATUS], 0x0A
    ; select queue 0 (control)
    mov word [edx + VIRTIO_QSELECT], 0
    mov ax, [edx + VIRTIO_QSIZE]
    mov [gpu_qsize], ax
    ; queue PFN = physical page of GPU_QUEUE
    mov eax, GPU_QUEUE
    shr eax, 12
    mov [edx + VIRTIO_QPFN], eax
    mov byte [gpu_ready], 1
    popad
    ret

; ------------------------------------------------------------
; Shell command: gpuinfo
shell_gpuinfo:
    pushad
    call gpu_report
    popad
    ret

gpu_report:
    pushad
    mov esi, gpu_label
    call display_puts
    mov eax, [gpu_mmio]
    call display_put_hex8
    mov esi, gpu_kind_label
    call display_puts
    movzx eax, byte [gpu_kind]
    call display_put_hex8
    mov esi, gpu_ready_label
    call display_puts
    movzx eax, byte [gpu_ready]
    call display_put_hex8
    call display_newline
    popad
    ret

gpu_mmio      dd 0
gpu_vendor    dw 0
gpu_device    dw 0
gpu_qsize     dw 0
gpu_kind      db 0
gpu_ready     db 0
gpu_tmp       dd 0
align 4096
GPU_QUEUE     resb 4096

gpu_label       db "  GPU mmio=", 0
gpu_kind_label  db " kind=", 0
gpu_ready_label db " ready=", 0
