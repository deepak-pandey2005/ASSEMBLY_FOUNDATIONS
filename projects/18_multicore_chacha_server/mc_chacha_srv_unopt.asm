; ==============================================================================
; projects/18_multicore_chacha_server/mc_chacha_srv_unopt.asm
; Single-Threaded Blocking TCP Server with Scalar ChaCha20 Stream Cipher (8083)
; ==============================================================================
;
; CPU EXECUTION & SCALAR CHACHA20 FLOW DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. BLOCKING TCP SERVER SETUP                                             |
; |    SYS_SOCKET(AF_INET, SOCK_STREAM) -> SYS_SETSOCKOPT(SO_REUSEADDR)      |
; |    SYS_BIND(0.0.0.0:8083) -> SYS_LISTEN(32)                              |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. SERIAL ACCEPT -> SCALAR CHACHA20 -> ECHO (.lp)                        |
; |    SYS_ACCEPT(43) [blocks] -> SYS_READ(64B into buf) -> r14 = len        |
; |    compute_chacha_scalar:                                                |
; |      rep movsd 16 dwords (chacha_init -> keystream)                      |
; |      10 double-rounds x 8 QR(a,b,c,d) macros (scalar add/xor/rol)        |
; |      16-dword add chacha_init[i] -> keystream[i]                         |
; |    Bytewise XOR (.xr): buf[i] ^= keystream[i] -> SYS_WRITE -> SYS_CLOSE  |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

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
    lea rsi, [rel chacha_init]          ; source = 64-byte ChaCha20 state matrix
    lea rdi, [rel keystream]            ; dest = 64-byte working keystream buffer
    mov ecx, 16                         ; 16 x 32-bit dwords = 64 bytes
    rep movsd                           ; copy initial state to keystream
    lea rdi, [rel keystream]
    mov ecx, 10                         ; 10 double-rounds = 20 ChaCha20 rounds
.rnd:
    ; 4 column quarter-rounds
    QR 0,4,8,12
    QR 1,5,9,13
    QR 2,6,10,14
    QR 3,7,11,15
    ; 4 diagonal quarter-rounds
    QR 0,5,10,15
    QR 1,6,11,12
    QR 2,7,8,13
    QR 3,4,9,14
    dec ecx                             ; ecx-- (updates ZF)
    jnz .rnd
    lea rsi, [rel chacha_init]
    xor ecx, ecx                        ; ecx = dword index (0..15)
.ab:
    mov eax, [rsi + rcx*4]              ; load initial state word
    add [rdi + rcx*4], eax              ; keystream[i] += chacha_init[i] (mod 2^32)
    inc ecx
    cmp ecx, 16
    jl .ab
    ret

_start:
    ; 32-bit writes zero-extend upper 32 bits of 64-bit registers
    mov eax, SYS_SOCKET                 ; rax = 41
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

    mov eax, SYS_BIND                   ; bind to 0.0.0.0:8083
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

.lp:
    mov eax, SYS_ACCEPT                 ; block until client connects
    mov edi, r12d
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .lp
    mov r13d, eax                       ; r13 = client fd (zero-extended)

    mov eax, SYS_READ                   ; read up to 64 bytes
    mov edi, r13d
    lea rsi, [rel buf]
    mov edx, 64
    syscall
    cmp rax, 0                          ; EOF or error?
    jle .cls
    mov r14, rax                        ; r14 = payload byte length

    call compute_chacha_scalar          ; generate 64B ChaCha20 keystream
    lea rsi, [rel keystream]
    lea rdi, [rel buf]
    xor ecx, ecx                        ; rcx = byte index
.xr:
    cmp rcx, r14                        ; all payload bytes XORed?
    jge .wr
    mov al, [rsi + rcx]                 ; load keystream[rcx]
    xor [rdi + rcx], al                 ; buf[rcx] ^= keystream[rcx]
    inc rcx
    jmp .xr
.wr:
    mov rdx, r14                        ; write encrypted/decrypted bytes back
    mov eax, SYS_WRITE
    mov edi, r13d
    lea rsi, [rel buf]
    syscall
.cls:
    mov eax, SYS_CLOSE                  ; close client fd
    mov edi, r13d
    syscall
    jmp .lp                             ; wait for next client
.err:
    EXIT_CODE 1
