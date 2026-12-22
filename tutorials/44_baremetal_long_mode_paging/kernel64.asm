; ==============================================================================
; tutorials/44_baremetal_long_mode_paging/kernel64.asm
; Bootable 64-Bit Long-Mode Micro-Kernel (Stage 1 MBR + Stage 2 Kernel)
;   - Stage 1 (512B @ 0x7C00): BIOS int 0x13 loads Stage 2 to 0x7E00
;   - Stage 2: 16-bit -> 4-level Paging -> 64-bit Long Mode
;   - Initializes COM1 UART (0x3F8), 8259 PIC, 256-entry 64-bit IDT, int 0x80
;   - Exits QEMU cleanly via isa-debug-exit (port 0xF4)
; ==============================================================================
;
; BARE-METAL 64-BIT KERNEL EXECUTION FLOW:
; +----------------------------------------------------------------------------+
; | [Stage 1 MBR @ 0x7C00] (16-bit Real Mode)                                  |
; |   int 0x13 (AH=0x02, AL=4) ---> Loads 4 sectors (2048B) to 0x0000:0x7E00   |
; |   jmp 0x0000:0x7E00                                                        |
; |         |                                                                  |
; |         v                                                                  |
; | [Stage 2 Boot @ 0x7E00] (16-bit -> 64-bit Long Mode)                       |
; |   Build 4-level Page Tables @ 0x1000 (PML4->PDPT->PD 2MiB huge page)       |
; |   CR4.PAE=1 -> CR3=0x1000 -> IA32_EFER.LME=1 -> lgdt -> CR0.PE|PG=1        |
; |   jmp 0x08:kernel64_main                                                   |
; |         |                                                                  |
; |         v                                                                  |
; | [64-bit Kernel @ kernel64_main] (RSP = 0x70000)                            |
; |   1. COM1 UART (0x3F8..0x3FD) @ 115200 8N1 -> serial_puts(msg_boot)        |
; |   2. 8259 PIC (0x20/0xA0) ICW1..4 -> remap IRQ0..15 -> 0x20..0x2F, mask all|
; |   3. 256-entry 64-bit IDT @ 0x20000 -> install vector 0x80 -> lidt         |
; |   4. `int 0x80` ---> CPU pushes SS/RSP/RFLAGS/CS/RIP ---> isr80_handler    |
; |                      prints msg_int80 ---> `iretq` pops 5-qword frame      |
; |   5. `out 0xF4, al` ---> QEMU isa-debug-exit terminates VM cleanly         |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte 64-Bit IDT Gate Descriptor (16 bytes):
;   [0..1]  offset[15:0]   | [2..3] selector (0x08) | [4] IST=0 | [5] type_attr (0x8E)
;   [6..7]  offset[31:16]  | [8..11] offset[63:32]  | [12..15] reserved (0)
; ==============================================================================

BITS 16
ORG 0x7C00

stage1_mbr:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    ; Load 4 sectors (2048 bytes) starting at sector 2 (cylinder 0, head 0) -> 0x7E00
    mov ah, 0x02
    mov al, 4
    mov ch, 0
    mov cl, 2
    mov dh, 0
    mov bx, 0x7E00
    int 0x13
    jc  .disk_err
    jmp 0x0000:0x7E00

.disk_err:
    hlt
    jmp .disk_err

times 510 - ($ - $$) db 0
dw 0xAA55

; ==============================================================================
; Stage 2 @ 0x8000 (Sectors 2..5)
; ==============================================================================
stage2_start:
    ; Zero 16 KB for 4-level page tables at 0x1000..0x4FFF
    mov di, 0x1000
    mov cx, 0x1000
    xor eax, eax
    rep stosd

    ; Identity-map first 2 MiB (PML4[0] -> PDPT[0] -> PD[0] 2MiB huge page)
    mov dword [0x1000], 0x2003
    mov dword [0x2000], 0x3003
    mov dword [0x3000], 0x0083

    ; CR4.PAE = 1
    mov eax, cr4
    or  eax, (1 << 5)
    mov cr4, eax

    ; CR3 = PML4 base (0x1000)
    mov eax, 0x1000
    mov cr3, eax

    ; IA32_EFER.LME = 1
    mov ecx, 0xC0000080
    rdmsr
    or  eax, (1 << 8)
    wrmsr

    ; Load 64-bit GDT and enable PE + PG
    lgdt [gdt64_desc]
    mov eax, cr0
    or  eax, 0x80000001
    mov cr0, eax

    jmp 0x08:kernel64_main

BITS 64
kernel64_main:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x70000

    ; 1. Initialize COM1 Serial UART (0x3F8) @ 115200 8N1
    mov dx, 0x3F9
    xor al, al
    out dx, al                          ; disable interrupts
    mov dx, 0x3FB
    mov al, 0x80                        ; DLAB = 1
    out dx, al
    mov dx, 0x3F8
    mov al, 0x01                        ; divisor = 1 (115200 baud)
    out dx, al
    mov dx, 0x3F9
    xor al, al
    out dx, al
    mov dx, 0x3FB
    mov al, 0x03                        ; 8N1
    out dx, al
    mov dx, 0x3FC
    mov al, 0x03                        ; DTR + RTS
    out dx, al

    lea rsi, [msg_boot]
    call serial_puts

    ; 2. Remap 8259 PIC (IRQ0..15 -> IDT 0x20..0x2F, masked)
    mov al, 0x11
    out 0x20, al
    out 0xA0, al
    mov al, 0x20
    out 0x21, al
    mov al, 0x28
    out 0xA1, al
    mov al, 0x04
    out 0x21, al
    mov al, 0x02
    out 0xA1, al
    mov al, 0x01
    out 0x21, al
    out 0xA1, al
    mov al, 0xFF                        ; mask all hardware IRQs for clean test
    out 0x21, al
    out 0xA1, al

    ; 3. Build 256-entry 64-bit IDT at 0x20000 (256 * 16 = 4096 bytes)
    mov rdi, 0x20000                ; RDI = IDT base address
    xor eax, eax                    ; RAX = 0
    mov ecx, 512                    ; 512 qwords = 4096 bytes
    rep stosq                       ; Zero-initialize entire 256-entry IDT

    ; Install handler for vector 0x80 (byte offset = 0x20000 + 0x80 * 16)
    lea rax, [isr80_handler]        ; RAX = 64-bit linear address of ISR
    mov rdi, 0x20000 + (0x80 * 16)  ; RDI = IDT[0x80] descriptor pointer
    mov word  [rdi + 0], ax         ; offset[15:0]
    mov word  [rdi + 2], 0x08       ; 64-bit code segment selector (GDT[1])
    mov byte  [rdi + 4], 0          ; IST = 0 (use current RSP)
    mov byte  [rdi + 5], 0x8E       ; Present(1) | DPL=00 | 64-bit Interrupt Gate(0xE)
    shr rax, 16                     ; Shift bits [31:16] into AX
    mov word  [rdi + 6], ax         ; offset[31:16]
    shr rax, 16                     ; Shift bits [63:32] into EAX
    mov dword [rdi + 8], eax        ; offset[63:32]
    mov dword [rdi + 12], 0         ; Reserved (must be 0)

    lidt [idt64_desc]               ; Load IDTR with 4095 limit & 0x20000 base
    lea rsi, [msg_idt]
    call serial_puts

    ; 4. Trigger software interrupt 0x80 in 64-bit Long Mode!
    ; CPU pushes SS, RSP, RFLAGS, CS, RIP onto stack and vectors to IDT[0x80]
    int 0x80

    lea rsi, [msg_exit]
    call serial_puts

    ; Exit QEMU cleanly via isa-debug-exit (port 0xF4)
    xor al, al                      ; Exit status 0
    out 0xF4, al                    ; Triggers QEMU exit when -device isa-debug-exit is attached
.hlt_lp:
    hlt                             ; Fallback halt loop if not running under QEMU debug-exit
    jmp .hlt_lp

; 64-bit Interrupt Service Routine for INT 0x80
isr80_handler:
    push rax                        ; Save caller-clobbered registers
    push rdx
    push rsi
    lea rsi, [msg_int80]
    call serial_puts
    pop rsi
    pop rdx
    pop rax
    iretq                           ; Pop RIP, CS, RFLAGS, RSP, SS (64-bit interrupt return)

; Poll COM1 Line Status Register (0x3FD bit 5 = THRE) and transmit NUL-terminated string
serial_puts:
    lodsb                           ; AL = [RSI], RSI++
    test al, al                     ; Check for NUL terminator
    jz .done
.wait_tx:
    mov dx, 0x3FD                   ; COM1 Line Status Register (LSR)
    in  al, dx                      ; Read LSR
    test al, 0x20                   ; Bit 5: Transmitter Holding Register Empty (THRE)
    jz .wait_tx                     ; Spin until UART is ready for next byte
    mov al, [rsi - 1]               ; Reload character byte
    mov dx, 0x3F8                   ; COM1 Transmitter Holding Register (THR)
    out dx, al                      ; Transmit byte over serial
    jmp serial_puts
.done:
    ret

align 8
gdt64:
    dq 0x0000000000000000
    dq 0x00AF9A000000FFFF               ; 0x08: 64-bit Code
    dq 0x00CF92000000FFFF               ; 0x10: 64-bit Data
gdt64_desc:
    dw $ - gdt64 - 1
    dd gdt64

idt64_desc:
    dw (256 * 16) - 1
    dq 0x20000

msg_boot:  db "[64-BIT LONG MODE KERNEL ONLINE] COM1 UART 0x3F8 OK", 13, 10, 0
msg_idt:   db "[IDT + 8259 PIC INITIALIZED] Triggering INT 0x80...", 13, 10, 0
msg_int80: db "[INT 0x80 HANDLED] 64-bit IRETQ returned cleanly!", 13, 10, 0
msg_exit:  db "[QEMU EXIT] Shutting down cleanly via port 0xF4.", 13, 10, 0

times 2560 - ($ - $$) db 0              ; Pad full image to 5 sectors (2560 bytes)
