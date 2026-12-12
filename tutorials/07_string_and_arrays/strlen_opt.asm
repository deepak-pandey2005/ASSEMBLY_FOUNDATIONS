; ==============================================================================
; tutorials/07_string_and_arrays/strlen_opt.asm
; Optimized AVX2 32-Byte/Cycle strlen() using vpcmpeqb + vpmovmskb + tzcnt
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 32
    test_str: db "Assembly Foundations Pure x86-64 AVX2 String Length Scanner!", 0
              times 32 db 0             ; 32B guard for safe unaligned YMM load
    msg_ok:   db "[+] [OPT AVX2 strlen] Verified 60-char string length in 2 YMM loads!", 10
    len_ok:   equ $ - msg_ok

section .text
global _start
_start:
    lea rdi, [rel test_str]
    vpxor ymm15, ymm15, ymm15
    xor rax, rax
.loop:
    vmovdqu ymm0, [rdi + rax]
    vpcmpeqb ymm0, ymm0, ymm15
    vpmovmskb ecx, ymm0
    test ecx, ecx
    jnz .found
    add rax, 32
    jmp .loop
.found:
    tzcnt ecx, ecx
    add rax, rcx
    vzeroupper

    cmp rax, 60
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
