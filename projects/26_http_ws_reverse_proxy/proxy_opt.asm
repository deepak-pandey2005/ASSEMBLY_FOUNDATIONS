; ==============================================================================
; projects/26_http_ws_reverse_proxy/proxy_opt.asm
; Pure x86-64 epoll HTTP Reverse Proxy (0.0.0.0:8084 -> 127.0.0.1:18084)
; Forwards client HTTP requests to backend socket and relays response back!
; ==============================================================================
%include "../../lib/io.inc"
%include "../../lib/net.inc"

section .data
    align 4
    listen_addr: SOCKADDR_IN_ANY 8084
    backend_addr:
        dw AF_INET
        dw 0xA446                       ; htons(18084) = 0x46A4 -> LE 0xA446
        db 127, 0, 0, 1                 ; 127.0.0.1
        dq 0
    reuse_val: dd 1
    msg_on: db "[+] [OPT Proxy] Reverse Proxy 0.0.0.0:8084 -> 127.0.0.1:18084", 10
    len_on: equ $ - msg_on

section .bss
    sfd:    resq 1
    epfd:   resq 1
    ev_tmp: resb 12
    events: resb 12 * 32
    io_buf: resb 4096

section .text
global _start
_start:
    mov eax, SYS_SOCKET
    mov edi, AF_INET
    mov esi, SOCK_STREAM | SOCK_NONBLOCK
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov [rel sfd], rax

    mov eax, SYS_SETSOCKOPT
    mov rdi, [rel sfd]
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEADDR
    lea r10, [rel reuse_val]
    mov r8d, 4
    syscall

    mov eax, SYS_BIND
    mov rdi, [rel sfd]
    lea rsi, [rel listen_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .err

    mov eax, SYS_LISTEN
    mov rdi, [rel sfd]
    mov esi, 64
    syscall

    mov eax, SYS_EPOLL_CREATE1
    xor edi, edi
    syscall
    mov [rel epfd], rax

    mov dword [rel ev_tmp], EPOLLIN
    mov rax, [rel sfd]
    mov qword [rel ev_tmp + 4], rax
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    mov rdx, [rel sfd]
    lea r10, [rel ev_tmp]
    syscall

    WRITE_FD STDOUT, msg_on, len_on

.ev_lp:
    mov eax, SYS_EPOLL_WAIT
    mov rdi, [rel epfd]
    lea rsi, [rel events]
    mov edx, 32
    mov r10d, -1
    syscall
    cmp eax, 0
    jle .ev_lp
    mov r12d, eax
    lea r13, [rel events]

.nx_ev:
    test r12d, r12d
    jz .ev_lp
    mov r14, [r13 + 4]
    cmp r14, [rel sfd]
    jne .proxy_req

.acc_lp:
    mov eax, SYS_ACCEPT4
    mov rdi, [rel sfd]
    xor esi, esi
    xor edx, edx
    mov r10d, SOCK_NONBLOCK
    syscall
    test eax, eax
    js .adv
    mov dword [rel ev_tmp], EPOLLIN
    mov qword [rel ev_tmp + 4], rax
    mov rdx, rax
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .acc_lp

.proxy_req:
    mov eax, SYS_READ
    mov rdi, r14
    lea rsi, [rel io_buf]
    mov edx, 4096
    syscall
    cmp rax, 0
    jle .cls_cli
    mov r15, rax                        ; req len

    ; Connect to upstream 127.0.0.1:18084
    mov eax, SYS_SOCKET
    mov edi, AF_INET
    mov esi, SOCK_STREAM
    xor edx, edx
    syscall
    test eax, eax
    js .cls_cli
    mov ebx, eax                        ; backend fd

    mov eax, SYS_CONNECT
    mov edi, ebx
    lea rsi, [rel backend_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .cls_bk

    ; Forward request -> relay full response stream until EOF
    mov eax, SYS_WRITE
    mov edi, ebx
    lea rsi, [rel io_buf]
    mov rdx, r15
    syscall

.relay_lp:
    mov eax, SYS_READ
    mov edi, ebx
    lea rsi, [rel io_buf]
    mov edx, 4096
    syscall
    cmp rax, 0
    jle .cls_bk
    mov rdx, rax
    mov eax, SYS_WRITE
    mov edi, r14d
    lea rsi, [rel io_buf]
    syscall
    jmp .relay_lp

.cls_bk:
    mov eax, SYS_CLOSE
    mov edi, ebx
    syscall
.cls_cli:
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, r14
    xor r10d, r10d
    syscall
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall

.adv:
    add r13, 12
    dec r12d
    jmp .nx_ev
.err:
    EXIT_CODE 1
