; ==============================================================================
; projects/17_io_uring_echo_server/uring_srv_unopt.asm
; Unoptimized Baseline: Blocking accept() TCP Echo Server on Port 8082
; ==============================================================================
%include "../common/io_helpers.inc"

%define SYS_SOCKET     41
%define SYS_ACCEPT     43
%define SYS_BIND       49
%define SYS_LISTEN     50
%define SYS_SETSOCKOPT 54

section .data
    align 4
    srv_addr:
        dw 2                            ; AF_INET
        dw 0x921F                       ; htons(8082)
        dd 0
        dq 0
    reuse_val: dd 1
    msg_on: db "[+] [UNOPT] Blocking TCP Echo Server on 0.0.0.0:8082", 10
    len_on: equ $ - msg_on

section .bss
    buf: resb 1024

section .text
global _start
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

.loop:
    mov eax, SYS_ACCEPT
    mov edi, r12d
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .loop
    mov r13d, eax
    mov eax, SYS_READ
    mov edi, r13d
    lea rsi, [rel buf]
    mov edx, 1024
    syscall
    cmp rax, 0
    jle .cls
    mov rdx, rax
    mov eax, SYS_WRITE
    mov edi, r13d
    lea rsi, [rel buf]
    syscall
.cls:
    mov eax, SYS_CLOSE
    mov edi, r13d
    syscall
    jmp .loop
.err:
    EXIT_CODE 1
