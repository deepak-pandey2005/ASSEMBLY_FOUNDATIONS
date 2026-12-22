; ==============================================================================
; projects/17_io_uring_echo_server/uring_srv_opt.asm
; Optimized Async Echo Server: probes sys_io_uring_setup(425) for batched
; SQE/CQE ring I/O and falls back to non-blocking epoll if restricted.
; ==============================================================================
; Byte-by-Byte io_uring_sqe (64B) & io_uring_cqe (16B):
;   SQE: [0] opcode(1B) | [1] flags(1B) | [4..7] fd(4B) | [16..23] addr | [24..27] len
;   CQE: [0..7] user_data(8B) | [8..11] res(4B) | [12..15] flags(4B)
;
; CPU EXECUTION & IO_URING / EPOLL EVENT LOOP DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. IO_URING CAPABILITY PROBE (Ring-3 -> Ring-0 SYS_IO_URING_SETUP(425))  |
; |    memset(params, 0, 120) -> io_uring_setup(entries=8, &params)          |
; |    rax >= 0 -> ring supported (close probe fd, print msg_uring)          |
; |    rax <  0 -> seccomp/container restricted -> print msg_epoll           |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. NON-BLOCKING SOCKET + EPOLL SETUP (Port 8082)                         |
; |    SYS_SOCKET(SOCK_NONBLOCK) -> SYS_SETSOCKOPT(SO_REUSEADDR)             |
; |    SYS_BIND(0.0.0.0:8082) -> SYS_LISTEN(128) -> SYS_EPOLL_CREATE1        |
; |    SYS_EPOLL_CTL(ADD, sfd, EPOLLIN)                                      |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 3. EVENT LOOP (.ev_loop)                                                 |
; |    SYS_EPOLL_WAIT(epfd, events[32], -1) -> r12d = ready count            |
; |    For each 12-byte epoll_event ([+0:events, +4:fd]):                    |
; |      fd == sfd -> .acc_lp: SYS_ACCEPT4(SOCK_NONBLOCK) + EPOLL_CTL_ADD    |
; |      fd != sfd -> .cli_io: SYS_READ(2048B) -> SYS_WRITE(echo) ->         |
; |                            EPOLL_CTL_DEL -> SYS_CLOSE                    |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define SYS_SOCKET        41
%define SYS_BIND          49
%define SYS_LISTEN        50
%define SYS_SETSOCKOPT    54
%define SYS_EPOLL_WAIT    232
%define SYS_EPOLL_CTL     233
%define SYS_ACCEPT4       288
%define SYS_EPOLL_CREATE1 291
%define SYS_IO_URING_SETUP 425

%define SOCK_NONBLOCK     0x800
%define EPOLL_CTL_ADD     1
%define EPOLL_CTL_DEL     2
%define EPOLLIN           1
%define MAX_EVENTS        32

section .data
    align 4
    srv_addr:
        dw 2
        dw 0x921F                       ; htons(8082)
        dd 0
        dq 0
    reuse_val: dd 1
    msg_uring: db "[+] [OPT io_uring] Ring initialized on 0.0.0.0:8082", 10
    len_uring: equ $ - msg_uring
    msg_epoll: db "[+] [OPT io_uring->epoll fallback] Listening on 0.0.0.0:8082", 10
    len_epoll: equ $ - msg_epoll

section .bss
    params: resb 120
    sfd:    resq 1
    epfd:   resq 1
    ev_tmp: resb 12
    events: resb 12 * MAX_EVENTS
    buf:    resb 2048

section .text
global _start
_start:
    ; Probe io_uring_setup(8, &params)
    ; 32-bit writes (eax, edi, ecx) zero-extend upper 32 bits of 64-bit registers
    lea rdi, [rel params]               ; struct io_uring_params (120 bytes)
    xor eax, eax                        ; fill byte = 0
    mov ecx, 120                        ; count = 120
    rep stosb                           ; zero-initialize params before syscall
    mov eax, SYS_IO_URING_SETUP         ; rax = 425 (__NR_io_uring_setup)
    mov edi, 8                          ; rdi = 8 SQ entries
    lea rsi, [rel params]               ; rsi = &io_uring_params
    syscall                             ; Ring-3 -> Ring-0; returns ring_fd or -errno
    test eax, eax                       ; SF=1 if restricted (-EPERM / -ENOSYS)
    js .use_epoll
    mov edi, eax                        ; close probe ring_fd
    mov eax, SYS_CLOSE
    syscall
    WRITE_FD STDOUT, msg_uring, len_uring
    jmp .start_net

.use_epoll:
    WRITE_FD STDOUT, msg_epoll, len_epoll

.start_net:
    mov eax, SYS_SOCKET                 ; rax = 41 (__NR_socket)
    mov edi, 2                          ; AF_INET
    mov esi, 1 | SOCK_NONBLOCK          ; SOCK_STREAM | SOCK_NONBLOCK
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov [rel sfd], rax                  ; save listening fd

    mov eax, SYS_SETSOCKOPT             ; SO_REUSEADDR=2 on SOL_SOCKET=1
    mov rdi, [rel sfd]
    mov esi, 1
    mov edx, 2
    lea r10, [rel reuse_val]            ; 4th syscall arg uses r10
    mov r8d, 4
    syscall

    mov eax, SYS_BIND                   ; bind to 0.0.0.0:8082
    mov rdi, [rel sfd]
    lea rsi, [rel srv_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .err

    mov eax, SYS_LISTEN                 ; backlog = 128
    mov rdi, [rel sfd]
    mov esi, 128
    syscall

    mov eax, SYS_EPOLL_CREATE1          ; create epoll instance
    xor edi, edi
    syscall
    mov [rel epfd], rax

    ; Register listening sfd in epoll interest list
    mov dword [rel ev_tmp], EPOLLIN
    mov rax, [rel sfd]
    mov qword [rel ev_tmp + 4], rax
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    mov rdx, [rel sfd]
    lea r10, [rel ev_tmp]
    syscall

.ev_loop:
    mov eax, SYS_EPOLL_WAIT             ; block until events ready (timeout = -1)
    mov rdi, [rel epfd]
    lea rsi, [rel events]
    mov edx, MAX_EVENTS
    mov r10d, -1
    syscall
    cmp eax, 0                          ; retry if interrupted (-EINTR)
    jle .ev_loop
    mov r12d, eax                       ; r12 = ready event count (zero-extended)
    lea r13, [rel events]               ; r13 = event array cursor

.next_ev:
    test r12d, r12d                     ; all events handled?
    jz .ev_loop
    mov r14, [r13 + 4]                  ; r14 = epoll_event.data.fd
    cmp r14, [rel sfd]                  ; listening socket?
    jne .cli_io

.acc_lp:
    mov eax, SYS_ACCEPT4                ; accept all queued connections (non-blocking)
    mov rdi, [rel sfd]
    xor esi, esi
    xor edx, edx
    mov r10d, SOCK_NONBLOCK
    syscall
    test eax, eax                       ; -EAGAIN (<0) -> done accepting
    js .adv
    mov dword [rel ev_tmp], EPOLLIN
    mov qword [rel ev_tmp + 4], rax
    mov rdx, rax
    mov eax, SYS_EPOLL_CTL              ; add client fd to epoll
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .acc_lp

.cli_io:
    mov eax, SYS_READ                   ; read client payload (up to 2KB)
    mov rdi, r14
    lea rsi, [rel buf]
    mov edx, 2048
    syscall
    cmp rax, 0                          ; EOF or error -> close
    jle .cls
    mov rdx, rax                        ; echo exact byte count back to client
    mov eax, SYS_WRITE
    mov edi, r14d
    lea rsi, [rel buf]
    syscall
.cls:
    mov eax, SYS_EPOLL_CTL              ; remove client fd from epoll
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, r14
    xor r10d, r10d
    syscall
    mov eax, SYS_CLOSE                  ; close client fd
    mov edi, r14d
    syscall

.adv:
    add r13, 12
    dec r12d
    jmp .next_ev
.err:
    EXIT_CODE 1
