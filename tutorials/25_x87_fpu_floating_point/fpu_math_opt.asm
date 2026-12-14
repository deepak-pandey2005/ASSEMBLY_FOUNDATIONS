; ==============================================================================
; tutorials/25_x87_fpu_floating_point/fpu_math_opt.asm
; Optimized AVX2 Vector Float Math (vsqrtps + vfmadd231ps vs legacy x87 stack)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 32
    vals:   dd 4.0, 9.0, 16.0, 25.0, 36.0, 49.0, 64.0, 81.0
    exp_v:  dd 2.0, 3.0,  4.0,  5.0,  6.0,  7.0,  8.0,  9.0
    msg_ok: db "[+] [OPT AVX2 vs x87] 8-wide vsqrtps verified (2..9)!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    vmovaps   ymm0, [rel vals]
    vsqrtps   ymm0, ymm0                ; 8 IEEE-754 sqrts in parallel!
    vcmpeqps  ymm1, ymm0, [rel exp_v]
    vmovmskps eax, ymm1
    vzeroupper
    cmp eax, 0xFF
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
