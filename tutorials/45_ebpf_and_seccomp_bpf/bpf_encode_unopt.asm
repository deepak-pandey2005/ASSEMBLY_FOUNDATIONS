; ==============================================================================
; tutorials/45_ebpf_and_seccomp_bpf/bpf_encode_unopt.asm
; Unoptimized baseline: constructs classic seccomp-bpf & 64-bit eBPF insns field-by-field
; ==============================================================================
;
; CPU STORE PIPELINE VISUAL (4 Separate Stores/Insn vs 1 Compile-Time QWORD):
; +----------------------------------------------------------------------------+
; | Unoptimized runtime emission (4 memory stores per 8-byte eBPF insn):       |
; |   [rdi+0] <- 0xB7 (1B store: opcode)   [rdi+1] <- 0x00 (1B store: regs)    |
; |   [rdi+2] <- 0x0000 (2B store: off)    [rdi+4] <- 42   (4B store: imm)     |
; |   (8 store micro-ops into .bss vs 0 runtime stores in packed .data QWORD)  |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte 64-Bit eBPF Instruction Encoding (8 bytes = 64 bits):
;   [0] opcode (8b) | [1] dst_reg:4 | src_reg:4 | [2..3] off (16b) | [4..7] imm (32b)
; ==============================================================================
%include "../../lib/io.inc"

section .data
    msg_ok: db "[+] [UNOPT] Constructed classic seccomp-bpf & 64-bit eBPF insns.", 10
    len_ok: equ $ - msg_ok

section .bss
    ebpf_prog: resq 4                   ; 4 eBPF instructions (32 bytes)

section .text
global _start
_start:
    lea rdi, [rel ebpf_prog]        ; RDI = RIP-relative ptr to .bss instruction buffer
    ; Insn 0: mov64 r0, 42 (opcode=0xB7, dst=0, src=0, off=0, imm=42)
    mov byte  [rdi + 0], 0xB7       ; Store 8-bit opcode (BPF_ALU64 | BPF_MOV | BPF_K)
    mov byte  [rdi + 1], 0x00       ; Store src_reg=0 (hi nibble) | dst_reg=0 (lo nibble)
    mov word  [rdi + 2], 0x0000     ; Store 16-bit signed offset = 0
    mov dword [rdi + 4], 42         ; Store 32-bit signed immediate = 42

    ; Insn 1: exit (opcode=0x95, dst=0, src=0, off=0, imm=0)
    mov byte  [rdi + 8], 0x95       ; Store 8-bit opcode (BPF_JMP | BPF_EXIT)
    mov byte  [rdi + 9], 0x00       ; Store src=0 | dst=0
    mov word  [rdi + 10], 0x0000    ; Store 16-bit offset = 0
    mov dword [rdi + 12], 0         ; Store 32-bit immediate = 0

    WRITE_FD STDOUT, msg_ok, len_ok ; Print completion message
    EXIT_CODE 0                     ; sys_exit(0)
