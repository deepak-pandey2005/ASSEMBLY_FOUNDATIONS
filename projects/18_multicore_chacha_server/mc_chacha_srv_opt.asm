; ==============================================================================
; projects/18_multicore_chacha_server/mc_chacha_srv_opt.asm
; Multi-Core sys_clone Thread-Pool + SO_REUSEPORT + epoll + SIMD ChaCha20
; Port: 8083
; ==============================================================================
%include "../common/io_helpers.inc"

%define SYS_SOCKET        41
%define SYS_BIND          49
%define SYS_LISTEN        50
%define SYS_SETSOCKOPT    54
%define SYS_CLONE         56
%define SYS_EPOLL_WAIT    232
%define SYS_EPOLL_CTL     233
%define SYS_ACCEPT4       288
%define SYS_EPOLL_CREATE1 291

%define CLONE_THREAD_FLG  0x00010F00    ; VM|FS|FILES|SIGHAND|THREAD
%define SOCK_NONBLOCK     0x800
%define SOL_SOCKET        1
%define SO_REUSEADDR      2
%define SO_REUSEPORT      15
%define EPOLL_CTL_ADD     1
%define EPOLL_CTL_DEL     2
%define EPOLLIN           1
%define MAX_EVENTS        32

section .data
    align 16
    chacha_init:
        dd 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574
        dd 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c
        dd 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c
        dd 0x00000001, 0x09000000, 0x4a000000, 0x00000000
    rot16_mask: db 2,3,0,1, 6,7,4,5, 10,11,8,9, 14,15,12,13
    rot8_mask:  db 3,0,1,2, 7,4,5,6, 11,8,9,10, 15,12,13,14

    align 4
    srv_addr:
        dw 2, 0x931F                    ; AF_INET, htons(8083)
        dd 0
        dq 0
    reuse_val: dd 1
    msg_on: db "[+] [OPT Multi-Core] 2x sys_clone + SO_REUSEPORT + epoll + SIMD ChaCha20 on :8083", 10
    len_on: equ $ - msg_on

section .text
global _start

%macro SIMD_ROTL 2
    movdqa xmm4, %1
    pslld  %1, %2
    psrld  xmm4, 32 - (%2)
    por    %1, xmm4
%endmacro

%macro SIMD_QR_PASS 0
    paddd  xmm0, xmm1
    pxor   xmm3, xmm0
    pshufb xmm3, xmm14
    paddd  xmm2, xmm3
    pxor   xmm1, xmm2
    SIMD_ROTL xmm1, 12
    paddd  xmm0, xmm1
    pxor   xmm3, xmm0
    pshufb xmm3, xmm15
    paddd  xmm2, xmm3
    pxor   xmm1, xmm2
    SIMD_ROTL xmm1, 7
%endmacro

; xor_chacha20_simd(rdi = 64B-aligned buf)
xor_chacha20_simd:
    movdqa xmm0, [rel chacha_init + 0]
    movdqa xmm1, [rel chacha_init + 16]
    movdqa xmm2, [rel chacha_init + 32]
    movdqa xmm3, [rel chacha_init + 48]
    movdqa xmm14, [rel rot16_mask]
    movdqa xmm15, [rel rot8_mask]
    mov ecx, 10
.rnd:
    SIMD_QR_PASS
    pshufd xmm1, xmm1, 0x39
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x93
    SIMD_QR_PASS
    pshufd xmm1, xmm1, 0x93
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x39
    dec ecx
    jnz .rnd

    paddd xmm0, [rel chacha_init + 0]
    paddd xmm1, [rel chacha_init + 16]
    paddd xmm2, [rel chacha_init + 32]
    paddd xmm3, [rel chacha_init + 48]

    pxor xmm0, [rdi + 0]
    pxor xmm1, [rdi + 16]
    pxor xmm2, [rdi + 32]
    pxor xmm3, [rdi + 48]
    movdqu [rdi + 0],  xmm0
    movdqu [rdi + 16], xmm1
    movdqu [rdi + 32], xmm2
    movdqu [rdi + 48], xmm3
    ret

; Thread-safe per-worker SO_REUSEPORT + epoll loop (uses stack-local buffers!)
worker_loop:
    sub rsp, 512                        ; stack locals: [rsp..+383]=events, [+384..+395]=ev_tmp, [+400..+463]=io_buf
    mov eax, SYS_SOCKET
    mov edi, 2
    mov esi, 1 | SOCK_NONBLOCK
    xor edx, edx
    syscall
    test eax, eax
    js .w_err
    mov r15d, eax                       ; sfd

    mov eax, SYS_SETSOCKOPT
    mov edi, r15d
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEADDR
    lea r10, [rel reuse_val]
    mov r8d, 4
    syscall

    mov eax, SYS_SETSOCKOPT
    mov edi, r15d
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEPORT
    lea r10, [rel reuse_val]
    mov r8d, 4
    syscall

    mov eax, SYS_BIND
    mov edi, r15d
    lea rsi, [rel srv_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .w_err

    mov eax, SYS_LISTEN
    mov edi, r15d
    mov esi, 128
    syscall

    mov eax, SYS_EPOLL_CREATE1
    xor edi, edi
    syscall
    mov ebx, eax                        ; epfd

    mov dword [rsp + 384], EPOLLIN
    mov [rsp + 388], r15
    mov eax, SYS_EPOLL_CTL
    mov edi, ebx
    mov esi, EPOLL_CTL_ADD
    mov edx, r15d
    lea r10, [rsp + 384]
    syscall

.ev_lp:
    mov eax, SYS_EPOLL_WAIT
    mov edi, ebx
    mov rsi, rsp
    mov edx, MAX_EVENTS
    mov r10d, -1
    syscall
    cmp eax, 0
    jle .ev_lp
    mov r12d, eax
    mov r13, rsp

.nx_ev:
    test r12d, r12d
    jz .ev_lp
    mov r14, [r13 + 4]
    cmp r14d, r15d
    jne .cli_io

.acc:
    mov eax, SYS_ACCEPT4
    mov edi, r15d
    xor esi, esi
    xor edx, edx
    mov r10d, SOCK_NONBLOCK
    syscall
    test eax, eax
    js .adv
    mov dword [rsp + 384], EPOLLIN
    mov [rsp + 388], rax
    mov rdx, rax
    mov eax, SYS_EPOLL_CTL
    mov edi, ebx
    mov esi, EPOLL_CTL_ADD
    lea r10, [rsp + 384]
    syscall
    jmp .acc

.cli_io:
    mov eax, SYS_READ
    mov edi, r14d
    lea rsi, [rsp + 400]
    mov edx, 64
    syscall
    cmp rax, 0
    jle .cls
    push rax
    lea rdi, [rsp + 408]                ; +8 because of push rax
    call xor_chacha20_simd
    pop rdx
    mov eax, SYS_WRITE
    mov edi, r14d
    lea rsi, [rsp + 400]
    syscall
.cls:
    mov eax, SYS_EPOLL_CTL
    mov edi, ebx
    mov esi, EPOLL_CTL_DEL
    mov edx, r14d
    xor r10d, r10d
    syscall
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall
.adv:
    add r13, 12
    dec r12d
    jmp .nx_ev
.w_err:
    EXIT_CODE 1

_start:
    WRITE_FD STDOUT, msg_on, len_on

    ; Allocate 16 KB stack for worker thread 1 via sys_mmap
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 16384
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .no_clone
    lea rsi, [rax + 16384]
    and rsi, ~15                        ; top of 16B-aligned child stack

    mov eax, SYS_CLONE
    mov edi, CLONE_THREAD_FLG
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall
    test eax, eax
    jz worker_loop                      ; child thread runs worker_loop

.no_clone:
    jmp worker_loop                     ; main thread also runs worker_loop!
