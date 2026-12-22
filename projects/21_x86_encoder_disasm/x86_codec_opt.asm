; ==============================================================================
; projects/21_x86_encoder_disasm/x86_codec_opt.asm
; x86-64 Instruction Encoder & ModR/M Field Decoder:
;   - Encodes `add rax, rdi` (REX.W=0x48, Opcode=0x01, ModR/M=0xF8) + `ret` (0xC3)
;   - Executes encoded function: fn(rdi=22) with rax-init=20 -> 42!
;   - Decodes ModR/M (mod=3, reg=7=RDI, rm=0=RAX) and prints verification!
; ==============================================================================
; Byte-by-Byte x86-64 Encoding & CPU Decoder Dataflow:
;   +-----------------------------------------------------------------------+
;   | Emitted RWX Buffer @ R12:                                             |
;   |   [+0..+4]: B8 14 00 00 00   -> mov eax, 20  (RAX = 0x00000000_00000014)|
;   |   [+5]    : 48               -> REX.W=1, R=0, X=0, B=0 (64-bit op)    |
;   |   [+6]    : 01               -> ADD r/m64, r64                        |
;   |   [+7]    : F8 (11_111_000b) -> ModR/M: mod=3 (reg-reg), reg=7 (RDI), |
;   |                                         rm=0 (RAX) => add rax, rdi    |
;   |   [+8]    : C3               -> RET                                   |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | ModR/M Bit-Field Decoder (reads [r12 + 7] = 0xF8 = 0b11_111_000):     |
;   |   bits[7:6] = (0xF8 >> 6)     = 3 (register-direct addressing)        |
;   |   bits[5:3] = (0xF8 >> 3) & 7 = 7 (reg = RDI)                         |
;   |   bits[2:0] =  0xF8       & 7 = 0 (r/m = RAX)                         |
;   | Then: EDI = 22 -> call r12 -> RAX = 20 + 22 = 42 -> cmp eax, 42       |
;   +-----------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

section .data
    msg_ok: db "[+] [OPT x86-64 CODEC] Encoded, executed & decoded ModR/M (48 01 F8 C3) -> 42!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    mov eax, SYS_MMAP                   ; RAX = 9 (sys_mmap); zero-extends RAX[63:32]=0
    xor edi, edi                        ; RDI = NULL (kernel chooses VA)
    mov esi, 4096                       ; RSI = 4096 bytes (1 page)
    mov edx, 7                          ; PROT_RWX (PROT_READ=1 | PROT_WRITE=2 | PROT_EXEC=4)
    mov r10d, 0x22                      ; MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                          ; R8 = -1 (no fd)
    xor r9d, r9d                        ; R9 = 0 (offset)
    syscall                             ; Ring-3 -> Ring-0; RAX = RWX buffer pointer
    cmp rax, -4095                      ; Check kernel error range [-4095, -1]
    jae .fail
    mov r12, rax                        ; Save RWX buffer base in callee-saved R12

    ; Encode: mov eax, 20 (B8 14 00 00 00) | add rax, rdi (48 01 F8) | ret (C3)
    mov byte  [r12 + 0], 0xB8           ; Opcode 0xB8 = MOV EAX, imm32 (zero-extends RAX)
    mov dword [r12 + 1], 20             ; Immediate 20 (0x00000014 in little-endian)
    mov byte  [r12 + 5], 0x48           ; REX.W (0100_1000b): selects 64-bit operand size
    mov byte  [r12 + 6], 0x01           ; ADD r/m64, r64 (dest=r/m, src=reg)
    ; Build ModR/M byte programmatically: (mod=3 << 6) | (reg=7 << 3) | (rm=0) = 0xF8
    mov eax, (3 << 6) | (7 << 3) | 0    ; EAX = 0xF8 (11_111_000b)
    mov [r12 + 7], al                   ; Write ModR/M byte at offset +7
    mov byte  [r12 + 8], 0xC3           ; RET (pops return RIP from stack)

    ; Decode ModR/M at [r12 + 7] and verify mod==3, reg==7, rm==0
    movzx ecx, byte [r12 + 7]           ; Zero-extend 1-byte ModR/M into ECX/RCX
    mov edx, ecx                        ; Copy ModR/M byte to EDX for bit-field extraction
    shr edx, 6                          ; mod = bits[7:6] (logical shift right, updates CF/ZF/SF)
    cmp edx, 3                          ; Verify mod == 3 (register-to-register mode)
    jne .fail
    mov edx, ecx                        ; Reload ModR/M byte
    shr edx, 3                          ; Shift reg field into bits[2:0]
    and edx, 7                          ; reg (RDI) = bits[5:3] masked with 0b111
    cmp edx, 7                          ; Verify reg == 7 (RDI encoding)
    jne .fail
    and ecx, 7                          ; rm (RAX) = bits[2:0] masked with 0b111
    test ecx, ecx                       ; Sets ZF=1 if rm == 0 (RAX encoding)
    jnz .fail

    ; Execute encoded machine code with rdi = 22 -> returns 20 + 22 = 42!
    mov edi, 22                         ; RDI = 22 (zero-extends RDI[63:32]=0)
    call r12                            ; Execute JIT-encoded x86-64 bytes at [R12]
    cmp eax, 42                         ; Verify 20 + 22 == 42
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
