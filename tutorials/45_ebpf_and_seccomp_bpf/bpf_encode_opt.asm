; ==============================================================================
; tutorials/45_ebpf_and_seccomp_bpf/bpf_encode_opt.asm
; Packed 64-bit eBPF & Seccomp-BPF Bytecode Emitter + In-Process eBPF VM Verifier
; ==============================================================================
;
; eBPF 64-BIT INSTRUCTION FORMAT & IN-PROCESS VM PIPELINE:
; +----------------------------------------------------------------------------+
; | 64-Bit eBPF Instruction Layout (8 bytes, little-endian in RAX):            |
; |   [63:32] imm (s32) | [31:16] off (s16) | [15:12] src | [11:8] dst | [7:0] op
; +----------------------------------------------------------------------------+
; | Fetch-Decode-Execute Loop (RCX = PC, RSI = &ebpf_prog, RDI = &regs[0..10]):|
; |   1. FETCH  : RAX = [RSI + RCX*8]                                          |
; |   2. DECODE : EDX = RAX[7:0]  (opcode)                                     |
; |               R8D = (RAX >> 8) & 0x0F (dst_reg)                            |
; |               R9  = sar(RAX, 32)      (sign-extended 32-bit immediate)     |
; |   3. EXECUTE:                                                              |
; |      0xB7 (ALU64|MOV|K) --> regs[dst] = R9   (r0 = 20);  PC++              |
; |      0x07 (ALU64|ADD|K) --> regs[dst] += R9  (r0 += 22); PC++              |
; |      0x95 (JMP|EXIT)    --> verify regs[0] == 42 --> sys_exit(0)           |
; +----------------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

; Pack a 64-bit eBPF instruction at compile time into a single QWORD!
%define EBPF_INSN(op, dst, src, off, imm) \
    ( ((imm) << 32) | (((off) & 0xFFFF) << 16) | ((((src) & 0xF) << 4 | ((dst) & 0xF)) << 8) | ((op) & 0xFF) )

section .data
    align 8
    ; eBPF program: r0 = 20; r0 += 22; exit -> returns 42
    ebpf_prog:
        dq EBPF_INSN(0xB7, 0, 0, 0, 20)     ; mov64 r0, 20
        dq EBPF_INSN(0x07, 0, 0, 0, 22)     ; add64 r0, 22
        dq EBPF_INSN(0x95, 0, 0, 0, 0)      ; exit

    msg_ok: db "[+] [OPT eBPF] Packed 64-bit eBPF bytecode executed -> r0=42!", 10
    len_ok: equ $ - msg_ok

section .bss
    regs: resq 11                       ; R0..R10 eBPF virtual registers

section .text
global _start
_start:
    lea rsi, [rel ebpf_prog]        ; RSI = base pointer to packed 64-bit eBPF instructions
    lea rdi, [rel regs]             ; RDI = base pointer to 11x 64-bit eBPF virtual regs (R0..R10)
    xor ecx, ecx                    ; ECX = 0 (virtual PC = 0; zero-extends RCX[63:32]=0)

.vm_loop:
    mov rax, [rsi + rcx*8]          ; Fetch 64-bit eBPF instruction at ebpf_prog[PC]
    movzx edx, al                   ; Zero-extend byte[0] (opcode) into EDX (and RDX)
    mov r8d, eax                    ; Copy lower 32 bits of instruction into R8D
    shr r8d, 8                      ; Shift byte[1] (src:4 | dst:4) down to bits [7:0]
    and r8d, 0x0F                   ; Mask bits [3:0] -> dst_reg (0..10), zero-extends R8
    mov r9, rax                     ; Copy full 64-bit instruction into R9
    sar r9, 32                      ; Arithmetic shift right 32 -> sign-extended 32-bit imm in R9

    cmp dl, 0xB7                    ; Check opcode == BPF_ALU64 | BPF_MOV | BPF_K (0xB7)
    je .op_mov_k                    ; Macro-op fused cmp+je
    cmp dl, 0x07                    ; Check opcode == BPF_ALU64 | BPF_ADD | BPF_K (0x07)
    je .op_add_k
    cmp dl, 0x95                    ; Check opcode == BPF_JMP | BPF_EXIT (0x95)
    je .op_exit
    jmp .fail                       ; Unknown opcode -> abort

.op_mov_k:
    mov [rdi + r8*8], r9            ; Execute: regs[dst_reg] = sign_ext(imm)
    inc ecx                         ; PC++
    jmp .vm_loop                    ; Fetch next eBPF instruction

.op_add_k:
    add [rdi + r8*8], r9            ; Execute: regs[dst_reg] += sign_ext(imm)
    inc ecx                         ; PC++
    jmp .vm_loop

.op_exit:
    cmp qword [rdi], 42             ; Verify eBPF return register R0 == 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok ; Print verification message
    EXIT_CODE 0                     ; sys_exit(0)

.fail:
    EXIT_CODE 1                     ; sys_exit(1) on mismatch or invalid opcode
