; ==============================================================================
; tutorials/47_chacha20_poly1305_aead/chacha20_unopt.asm
; Scalar ChaCha20 20-Round Block Function (RFC 8439 Section 2.3.2)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 16
    init_state:
        dd 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574 ; "expand 32-byte k"
        dd 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c ; key[0..3]
        dd 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c ; key[4..7]
        dd 0x00000001, 0x09000000, 0x4a000000, 0x00000000 ; ctr=1, nonce
    msg_ok: db "[+] [UNOPT ChaCha20] RFC 8439 Section 2.3.2 vector verified!", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 16
    st_buf: resd 16

section .text
global _start

; QR(a_idx, b_idx, c_idx, d_idx) on [rdi + idx*4]
%macro QR 4
    mov eax, [rdi + (%1)*4]
    add eax, [rdi + (%2)*4]
    mov [rdi + (%1)*4], eax
    xor eax, [rdi + (%4)*4]
    rol eax, 16
    mov [rdi + (%4)*4], eax

    mov eax, [rdi + (%3)*4]
    add eax, [rdi + (%4)*4]
    mov [rdi + (%3)*4], eax
    xor eax, [rdi + (%2)*4]
    rol eax, 12
    mov [rdi + (%2)*4], eax

    mov eax, [rdi + (%1)*4]
    add eax, [rdi + (%2)*4]
    mov [rdi + (%1)*4], eax
    xor eax, [rdi + (%4)*4]
    rol eax, 8
    mov [rdi + (%4)*4], eax

    mov eax, [rdi + (%3)*4]
    add eax, [rdi + (%4)*4]
    mov [rdi + (%3)*4], eax
    xor eax, [rdi + (%2)*4]
    rol eax, 7
    mov [rdi + (%2)*4], eax
%endmacro

_start:
    lea rsi, [rel init_state]
    lea rdi, [rel st_buf]
    mov ecx, 16
    rep movsd

    lea rdi, [rel st_buf]
    mov ecx, 10                         ; 10 double-rounds = 20 rounds
.rnd:
    QR 0, 4,  8, 12
    QR 1, 5,  9, 13
    QR 2, 6, 10, 14
    QR 3, 7, 11, 15
    QR 0, 5, 10, 15
    QR 1, 6, 11, 12
    QR 2, 7,  8, 13
    QR 3, 4,  9, 14
    dec ecx
    jnz .rnd

    lea rsi, [rel init_state]
    xor ecx, ecx
.add_back:
    mov eax, [rsi + rcx*4]
    add [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jl .add_back

    ; RFC 8439 Sec 2.3.2 first 4 keystream bytes: 10 f1 e7 e4 -> 0xe4e7f110
    cmp dword [rel st_buf], 0xE4E7F110
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
