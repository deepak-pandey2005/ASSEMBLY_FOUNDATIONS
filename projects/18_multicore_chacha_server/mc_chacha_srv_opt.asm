; ==============================================================================
; projects/18_multicore_chacha_server/mc_chacha_srv_opt.asm
; Multi-Core sys_clone Thread-Pool + SO_REUSEPORT + epoll + SIMD ChaCha20
; Port: 8083
; ==============================================================================
;
; CPU EXECUTION, MULTI-CORE CLONE & SIMD CHACHA20 DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. MULTI-CORE THREAD SPAWN (_start -> SYS_CLONE(56))                     |
; |    SYS_MMAP(16KB RW) -> child stack top (rsi & ~15)                      |
; |    SYS_CLONE(CLONE_VM|FS|FILES|SIGHAND|THREAD)                           |
; |      +--> Child Thread (rax == 0)  --> worker_loop (stack-local buffers) |
; |      +--> Main Thread  (rax > 0)   --> worker_loop (own stack locals!)   |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. PER-THREAD SO_REUSEPORT + EPOLL EVENT LOOP (worker_loop)              |
; |    Each thread binds its own sfd with SO_REUSEPORT (kernel load-balances)|
; |    Stack frame (512B): [rsp..+383]=events | [+384..+395]=ev_tmp |        |
; |                        [+400..+463]=io_buf (thread-private, lock-free!)  |
; |    SYS_EPOLL_WAIT -> SYS_ACCEPT4 -> SYS_READ(64B) -> xor_chacha20_simd   |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 3. SSE/SSSE3 SIMD CHACHA20 (xor_chacha20_simd: 4x4 Matrix in XMM0..XMM3) |
; |    xmm0 = [c0, c1, c2, c3] ("expand 32-byte k")                          |
; |    xmm1 = [k0, k1, k2, k3]   xmm2 = [k4, k5, k6, k7]                     |
; |    xmm3 = [ctr, n0, n1, n2]                                              |
; |    10 double-rounds:                                                     |
; |      SIMD_QR_PASS (column): paddd + pxor + pshufb(rot16/rot8) + pslld/psrld|
; |      pshufd (0x39, 0x4E, 0x93) aligns diagonals into columns!            |
; |      SIMD_QR_PASS (diagonal) -> pshufd (0x93, 0x4E, 0x39) restores!      |
; |    Add chacha_init -> pxor with 64B plaintext -> movdqu [rdi+0..48]      |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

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
    ; Load 4x4 ChaCha20 initial state matrix into 4 x 128-bit XMM registers
    movdqa xmm0, [rel chacha_init + 0]  ; row 0: constants
    movdqa xmm1, [rel chacha_init + 16] ; row 1: key[0..3]
    movdqa xmm2, [rel chacha_init + 32] ; row 2: key[4..7]
    movdqa xmm3, [rel chacha_init + 48] ; row 3: counter + nonce[0..2]
    movdqa xmm14, [rel rot16_mask]      ; SSSE3 pshufb byte-permutation mask for rotl32(x,16)
    movdqa xmm15, [rel rot8_mask]       ; SSSE3 pshufb byte-permutation mask for rotl32(x,8)
    mov ecx, 10                         ; 10 double-rounds = 20 ChaCha20 rounds
.rnd:
    SIMD_QR_PASS                        ; 4 parallel column quarter-rounds
    pshufd xmm1, xmm1, 0x39             ; rotate row 1 left by 1 dword (align diagonals)
    pshufd xmm2, xmm2, 0x4E             ; rotate row 2 by 2 dwords
    pshufd xmm3, xmm3, 0x93             ; rotate row 3 right by 1 dword
    SIMD_QR_PASS                        ; 4 parallel diagonal quarter-rounds
    pshufd xmm1, xmm1, 0x93             ; un-rotate row 1 back to column order
    pshufd xmm2, xmm2, 0x4E             ; un-rotate row 2
    pshufd xmm3, xmm3, 0x39             ; un-rotate row 3
    dec ecx                             ; ecx-- (updates ZF)
    jnz .rnd

    ; Finalize keystream block: state += initial_state (mod 2^32 per 32-bit lane)
    paddd xmm0, [rel chacha_init + 0]
    paddd xmm1, [rel chacha_init + 16]
    paddd xmm2, [rel chacha_init + 32]
    paddd xmm3, [rel chacha_init + 48]

    ; XOR 64-byte keystream with plaintext/ciphertext buffer at [rdi]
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
    ; 32-bit writes (eax, esi, edx, r10d, r9d) zero-extend upper 32 bits
    mov eax, SYS_MMAP                   ; rax = 9 (__NR_mmap)
    xor edi, edi                        ; addr = NULL
    mov esi, 16384                      ; 16 KB thread stack
    mov edx, 3                          ; PROT_READ | PROT_WRITE
    mov r10d, 0x22                      ; MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                          ; fd = -1
    xor r9d, r9d                        ; offset = 0
    syscall                             ; Ring-3 -> Ring-0
    cmp rax, -4095                      ; check [-4095, -1] error range
    jae .no_clone
    lea rsi, [rax + 16384]              ; x86-64 stack grows downward -> start at top
    and rsi, ~15                        ; enforce 16-byte stack alignment

    mov eax, SYS_CLONE                  ; rax = 56 (__NR_clone)
    mov edi, CLONE_THREAD_FLG           ; shared VM/FS/FILES/SIGHAND + CLONE_THREAD
    xor edx, edx                        ; parent_tid = NULL
    xor r10d, r10d                      ; child_tid = NULL
    xor r8d, r8d                        ; tls = 0
    syscall                             ; Ring-3 -> Ring-0; returns 0 in child, tid in parent
    test eax, eax                       ; ZF=1 in newly spawned worker thread
    jz worker_loop                      ; child thread enters worker_loop on its 16KB stack

.no_clone:
    jmp worker_loop                     ; main thread also runs worker_loop (2-core pool)!
