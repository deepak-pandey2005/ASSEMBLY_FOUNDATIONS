; ==============================================================================
; tutorials/43_avx512_masking_and_zmm/avx512_demo_unopt.asm
; Unoptimized baseline: scalar conditional masked 16-int array addition
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 64
    arr_a: dd 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16
    arr_b: dd 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
    mask16: dw 0x5555                   ; every even lane (0,2,4,...,14)
    msg_ok: db "[+] [UNOPT] Scalar masked 16-lane add complete.", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 64
    out_arr: resd 16

section .text
global _start
_start:
    lea rsi, [rel arr_a]
    lea rdx, [rel arr_b]
    lea rdi, [rel out_arr]
    movzx r8d, word [rel mask16]
    xor ecx, ecx
.loop:
    bt r8d, ecx
    jnc .zero
    mov eax, [rsi + rcx*4]
    add eax, [rdx + rcx*4]
    mov [rdi + rcx*4], eax
    jmp .next
.zero:
    mov dword [rdi + rcx*4], 0
.next:
    inc ecx
    cmp ecx, 16
    jl .loop

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
