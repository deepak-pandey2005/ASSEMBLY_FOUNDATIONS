; ==============================================================================
; projects/17_io_uring_echo_server/uring_srv_unopt.asm
; Unoptimized Baseline: Blocking accept() TCP Echo Server on Port 8082
; ==============================================================================
;
; CPU EXECUTION & BLOCKING SYSCALL FLOW:
; +--------------------------------------------------------------------------+
; | 1. SOCKET SETUP (Ring-3 -> Ring-0)                                       |
; |    SYS_SOCKET(AF_INET, SOCK_STREAM) -> r12d = sfd                        |
; |    SYS_SETSOCKOPT(SO_REUSEADDR) -> SYS_BIND(:8082) -> SYS_LISTEN(32)     |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. SERIAL BLOCKING ECHO LOOP (.loop)                                     |
; |    SYS_ACCEPT(43) [blocks thread] -> r13d = client_fd                    |
; |    SYS_READ(0, buf, 1024) -> SYS_WRITE(1, buf, rax) -> SYS_CLOSE(3)      |
; |    (1 client at a time; no multiplexing, no non-blocking I/O)            |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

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
    ; 32-bit writes zero-extend upper 32 bits of 64-bit registers
    mov eax, SYS_SOCKET                 ; rax = 41 (__NR_socket)
    mov edi, 2                          ; AF_INET
    mov esi, 1                          ; SOCK_STREAM (blocking)
    xor edx, edx
    syscall                             ; Ring-3 -> Ring-0
    test eax, eax                       ; SF=1 if fd < 0
    js .err
    mov r12d, eax                       ; r12 = listening fd (zero-extended)

    mov eax, SYS_SETSOCKOPT             ; SO_REUSEADDR=2 on SOL_SOCKET=1
    mov edi, r12d
    mov esi, 1
    mov edx, 2
    lea r10, [rel reuse_val]            ; 4th syscall arg uses r10
    mov r8d, 4
    syscall

    mov eax, SYS_BIND                   ; bind to 0.0.0.0:8082
    mov edi, r12d
    lea rsi, [rel srv_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .err

    mov eax, SYS_LISTEN                 ; backlog = 32
    mov edi, r12d
    mov esi, 32
    syscall
    WRITE_FD STDOUT, msg_on, len_on

.loop:
    mov eax, SYS_ACCEPT                 ; block until incoming TCP connection
    mov edi, r12d
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .loop
    mov r13d, eax                       ; r13 = client fd (zero-extended)
    mov eax, SYS_READ                   ; read up to 1024 bytes
    mov edi, r13d
    lea rsi, [rel buf]
    mov edx, 1024
    syscall
    cmp rax, 0                          ; EOF or error?
    jle .cls
    mov rdx, rax                        ; echo exact byte count
    mov eax, SYS_WRITE
    mov edi, r13d
    lea rsi, [rel buf]
    syscall
.cls:
    mov eax, SYS_CLOSE                  ; close client fd
    mov edi, r13d
    syscall
    jmp .loop                           ; wait for next client
.err:
    EXIT_CODE 1
