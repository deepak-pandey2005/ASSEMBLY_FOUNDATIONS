; ==============================================================================
; Program: bootloader.asm
; Description: 16-bit Real Mode MBR Boot Sector (Loads at 0x7C00)
; Architecture: x86 Bare-Metal (No OS, executes directly on CPU)
; Assembler: NASM (Raw Binary output: `nasm -f bin bootloader.asm -o bootloader.bin`)
;
; Test with QEMU:
;   qemu-system-x86_64 -drive format=raw,file=bootloader.bin
; ==============================================================================
;
; Equivalent Conceptual C Representation (Embedded Bare-Metal):
; ------------------------------------------------------------------------------
; // BIOS Video Interrupt 0x10 Teletype Service in freestanding C:
; static inline void bios_putchar(char c) {
;     __asm__ volatile (
;         "movb $0x0e, %%ah\n"
;         "movb %0, %%al\n"
;         "int $0x10\n"
;         :
;         : "r"(c)
;         : "ax"
;     );
; }
;
; void bios_print(const char *str) {
;     while (*str != '\0') {
;         bios_putchar(*str++);
;     }
; }
;
; void __attribute__((section(".text.entry"))) main(void) {
;     // Data segment registers DS, ES, SS = 0, Stack pointer SP = 0x7C00
;     bios_print("========================================\r\n"
;                " [!] Booted Assembly Foundations OS!    \r\n"
;                " Pure x86 Bare-Metal MBR Execution!     \r\n"
;                "========================================\r\n");
;     while (1) {
;         __asm__ volatile ("cli; hlt");
;     }
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (16-bit x86 Real Mode Bare-Metal Boot Flow):
; ------------------------------------------------------------------------------
;  Power-On / Reset -> BIOS POST -> Reads LBA 0 (512B) if [0x7DFE..0x7DFF]==0xAA55
;
;   Physical Memory Map (16-bit Real Mode: PhysAddr = (Segment << 4) + Offset)
;   +-----------------------------------------------------------------------+
;   | 0x00000 - 0x003FF | IVT (Interrupt Vector Table: 256 x 4B CS:IP)      |
;   |                   |   INT 0x10 vector @ 0x0040 -> BIOS Video ROM      |
;   | ...               |                                                   |
;   | <-- 0x07C00       | Stack grows DOWNWARD from SS:SP = 0x0000:0x7C00   |
;   +-------------------+---------------------------------------------------+
;   | 0x07C00 - 0x07DFF | 512-byte MBR Boot Sector ([org 0x7c00])           |
;   |   0x7DFE..0x7DFF  |   Magic Boot Signature: 0x55, 0xAA (dw 0xAA55)    |
;   +-----------------------------------------------------------------------+
;
;   Register & Execution Pipeline:
;   +--------+    xor ax, ax     +------------------------+
;   |  CPU   | ----------------> | DS = ES = SS = 0x0000  | (Flat 64KB segment 0)
;   | 16-bit |    mov sp,0x7c00  | SP = 0x7C00            | (Stack below code)
;   |  Real  |    mov si,msg     | SI -> boot_msg         |
;   |  Mode  |    call print_str +------------------------+
;   +--------+         |
;                      v
;          +-----------------------+    AL == 0 (ZF=1)
;          | .loop: lodsb          | -------------------> popa -> ret -> cli; hlt
;          |  AL = [DS:SI], SI+=1  |
;          |  AH = 0x0E            |
;          |  INT 0x10 ------------+--> Pushes FLAGS, CS, IP onto SS:SP stack,
;          +-----------------------+    clears IF/TF, jumps to IVT[0x10] (BIOS)
;                                       to write char in AL to VGA/serial TTY.
; ==============================================================================

[org 0x7c00]                    ; Assembler origin: BIOS loads MBR at physical 0x07C00 (CS:IP = 0x0000:0x7C00 or 0x07C0:0x0000)
[bits 16]                       ; Emit 16-bit Real Mode machine instructions (default operand/address size = 16-bit)

start:
    ; Initialize segment registers to 0x0000 so (Seg << 4) + Offset == Offset.
    ; Note: x86 cannot load segment registers directly from an immediate; must go through a GPR (AX).
    ; C equivalent: DS = ES = SS = 0; SP = 0x7C00;
    xor ax, ax                  ; AX = 0 (shorter 2-byte encoding than mov ax,0; clears CF/OF, sets ZF=1, PF=1, SF=0)
    mov ds, ax                  ; DS = 0x0000 (Data Segment base = 0x00000 for [org 0x7c00] data accesses)
    mov es, ax                  ; ES = 0x0000 (Extra Segment base = 0x00000)
    mov ss, ax                  ; SS = 0x0000 (CPU inhibits maskable interrupts for 1 instruction after MOV SS)
    mov sp, 0x7c00              ; SP = 0x7C00; stack grows downward (0x7BFE, 0x7BFC...) safely below bootloader code

    ; Print boot message via BIOS teletype service
    ; C equivalent: bios_print(boot_msg);
    mov si, boot_msg            ; SI = 16-bit offset of boot_msg (within DS=0x0000 segment)
    call print_string           ; Decrements SP by 2, pushes return IP onto stack, jumps to print_string

hang:
    ; Park the CPU cleanly in a low-power halt loop
    ; C equivalent: while (1) { __asm__ volatile ("cli; hlt"); }
    cli                         ; Clear Interrupt Flag (FLAGS.IF = 0): ignore maskable hardware IRQs
    hlt                         ; Enter C1 halt state until NMI/RESET (since IF=0, maskable IRQs won't wake it)
    jmp hang                    ; Safety loop in case an NMI (Non-Maskable Interrupt) wakes the CPU

; ------------------------------------------------------------------------------
; Routine: print_string
; Input: DS:SI = pointer to null-terminated ASCII string
; Uses BIOS Interrupt 0x10, Service 0x0E (Teletype Output)
; C equivalent: void bios_print(const char *str)
; ------------------------------------------------------------------------------
print_string:
    pusha                       ; Push 8 x 16-bit GPRs (AX, CX, DX, BX, original SP, BP, SI, DI) -> SP -= 16
.loop:
    lodsb                       ; Read byte at [DS:SI] into AL; advance SI += 1 (assumes FLAGS.DF == 0)
    cmp al, 0                   ; Compute (AL - 0) without storing; updates ZF, SF, PF, CF, AF, OF
    je .done                    ; Branch if ZF == 1 (AL == '\0', end of string)
    mov ah, 0x0e                ; AH = 0x0E (BIOS Video Teletype Output function; BH=page 0, BL=color in gfx mode)
    int 0x10                    ; Software interrupt 0x10: push FLAGS, CS, IP; clear IF; vector via IVT[0x10]
    jmp .loop                   ; Unconditional relative jump back to .loop for next character
.done:
    popa                        ; Restore all 8 16-bit GPRs from stack -> SP += 16
    ret                         ; Pop 16-bit return IP from [SS:SP] and resume at caller (hang)

; ------------------------------------------------------------------------------
; Data Strings
; ------------------------------------------------------------------------------
boot_msg:
    db "========================================", 13, 10
    db " [!] Booted Assembly Foundations OS!    ", 13, 10
    db " Pure x86 Bare-Metal MBR Execution!     ", 13, 10
    db "========================================", 13, 10, 0

; ------------------------------------------------------------------------------
; Boot Sector Signature Padding
; A valid boot sector must be exactly 512 bytes, ending in 0xAA55
; ------------------------------------------------------------------------------
times 510 - ($ - $$) db 0       ; Pad remainder of sector with zeroes
dw 0xaa55                       ; MBR Boot signature (Little Endian: 0x55, 0xAA)
