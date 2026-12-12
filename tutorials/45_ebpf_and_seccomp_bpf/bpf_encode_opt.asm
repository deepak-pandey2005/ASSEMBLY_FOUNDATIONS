; ==============================================================================
; tutorials/45_ebpf_and_seccomp_bpf/bpf_encode_opt.asm
; Packed 64-bit eBPF & Seccomp-BPF Bytecode Emitter + In-Process eBPF VM Verifier
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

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
    lea rsi, [rel ebpf_prog]
    lea rdi, [rel regs]
    xor ecx, ecx                        ; PC = 0

.vm_loop:
    mov rax, [rsi + rcx*8]              ; fetch 64-bit eBPF instruction
    movzx edx, al                       ; opcode
    mov r8d, eax
    shr r8d, 8
    and r8d, 0x0F                       ; dst_reg
    mov r9, rax
    sar r9, 32                          ; sign-extended 32-bit imm

    cmp dl, 0xB7                        ; BPF_ALU64 | BPF_MOV | BPF_K
    je .op_mov_k
    cmp dl, 0x07                        ; BPF_ALU64 | BPF_ADD | BPF_K
    je .op_add_k
    cmp dl, 0x95                        ; BPF_JMP | BPF_EXIT
    je .op_exit
    jmp .fail

.op_mov_k:
    mov [rdi + r8*8], r9
    inc ecx
    jmp .vm_loop

.op_add_k:
    add [rdi + r8*8], r9
    inc ecx
    jmp .vm_loop

.op_exit:
    cmp qword [rdi], 42                 ; R0 == 42?
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0

.fail:
    EXIT_CODE 1
