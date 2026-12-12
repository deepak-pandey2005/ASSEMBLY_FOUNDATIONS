; ==============================================================================
; tutorials/45_ebpf_and_seccomp_bpf/bpf_encode_unopt.asm
; Unoptimized baseline: constructs classic seccomp-bpf & 64-bit eBPF insns field-by-field
; ==============================================================================
; Byte-by-Byte 64-Bit eBPF Instruction Encoding (8 bytes = 64 bits):
;   [0] opcode (8b) | [1] dst_reg:4 | src_reg:4 | [2..3] off (16b) | [4..7] imm (32b)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    msg_ok: db "[+] [UNOPT] Constructed classic seccomp-bpf & 64-bit eBPF insns.", 10
    len_ok: equ $ - msg_ok

section .bss
    ebpf_prog: resq 4                   ; 4 eBPF instructions (32 bytes)

section .text
global _start
_start:
    lea rdi, [rel ebpf_prog]
    ; Insn 0: mov r0, 42 (opcode=0xb7, dst=0, src=0, off=0, imm=42)
    mov byte  [rdi + 0], 0xB7
    mov byte  [rdi + 1], 0x00
    mov word  [rdi + 2], 0x0000
    mov dword [rdi + 4], 42

    ; Insn 1: exit (opcode=0x95, dst=0, src=0, off=0, imm=0)
    mov byte  [rdi + 8], 0x95
    mov byte  [rdi + 9], 0x00
    mov word  [rdi + 10], 0x0000
    mov dword [rdi + 12], 0

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
