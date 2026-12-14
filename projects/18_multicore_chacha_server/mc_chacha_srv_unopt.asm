; ==============================================================================
; projects/18_multicore_chacha_server/mc_chacha_srv_unopt.asm
; Single-Threaded Blocking TCP Server with Scalar ChaCha20 Stream Cipher (8083)
; ==============================================================================
%include "../common/io_helpers.inc"

%define SYS_SOCKET     41
%define SYS_ACCEPT     43
%define SYS_BIND       49
%define SYS_LISTEN     50
%define SYS_SETSOCKOPT 54

section .data
    align 16
    chacha_init:
        dd 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574
        dd 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c
        dd 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c
        dd 0x00000001, 0x09000000, 0x4a000000, 0x00000000
    align 4
    srv_addr:
        dw 2, 0x931F                    ; AF_INET, htons(8083)
        dd 0
        dq 0
    reuse_val: dd 1
    msg_on: db "[+] [UNOPT] Single-thread ChaCha20 TCP Server on 0.0.0.0:8083", 10
    len_on: equ $ - msg_on

section .bss
    alignb 16
    keystream: resb 64
    buf:       resb 64

section .text
global _start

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

compute_chacha_scalar:
    lea rsi, [rel chacha_init]
    lea rdi, [rel keystream]
    mov ecx, 16
    rep movsd
    lea rdi, [rel keystream]
    mov ecx, 10
.rnd:
    QR 0,4,8,12
    QR 1,5,9,13
    QR 2,6,10,14
    QR 3,7,11,15
    QR 0,5,10,15
    QR 1,6,11,12
    QR 2,7,8,13
    QR 3,4,9,14
    dec ecx
    jnz .rnd
    lea rsi, [rel chacha_init]
    xor ecx, ecx
.ab:
    mov eax, [rsi + rcx*4]
    add [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jl .ab
    ret

_start:
    mov eax, SYS_SOCKET
    mov edi, 2
    mov esi, 1
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov r12d, eax

    mov eax, SYS_SETSOCKOPT
    mov edi, r12d
    mov esi, 1
    mov edx, 2
    lea r10, [rel reuse_val]
    mov r8d, 4
    syscall

    mov eax, SYS_BIND
    mov edi, r12d
    lea rsi, [rel srv_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .err

    mov eax, SYS_LISTEN
    mov edi, r12d
    mov esi, 32
    syscall
    WRITE_FD STDOUT, msg_on, len_on

.lp:
    mov eax, SYS_ACCEPT
    mov edi, r12d
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .lp
    mov r13d, eax

    mov eax, SYS_READ
    mov edi, r13d
    lea rsi, [rel buf]
    mov edx, 64
    syscall
    cmp rax, 0
    jle .cls
    mov r14, rax

    call compute_chacha_scalar
    lea rsi, [rel keystream]
    lea rdi, [rel buf]
    xor ecx, ecx
.xr:
    cmp rcx, r14
    jge .wr
    mov al, [rsi + rcx]
    xor [rdi + rcx], al
    inc rcx
    jmp .xr
.wr:
    mov rdx, r14
    mov eax, SYS_WRITE
    mov edi, r13d
    lea rsi, [rel buf]
    syscall
.cls:
    mov eax, SYS_CLOSE
    mov edi, r13d
    syscall
    jmp .lp
.err:
    EXIT_CODE 1
