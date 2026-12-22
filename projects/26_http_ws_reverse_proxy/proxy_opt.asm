; ==============================================================================
; projects/26_http_ws_reverse_proxy/proxy_opt.asm
; Pure x86-64 epoll HTTP Reverse Proxy (0.0.0.0:8084 -> 127.0.0.1:18084)
; Forwards client HTTP requests to backend socket and relays response back!
;
; CPU Execution & Ring-3 <-> Ring-0 epoll Reverse-Proxy Event Loop:
;   +-----------------------------------------------------------------------+
;   | 1. Setup:                                                             |
;   |    SYS_SOCKET(AF_INET, SOCK_STREAM|NONBLOCK) -> [sfd]                 |
;   |    SYS_SETSOCKOPT(SO_REUSEADDR) -> SYS_BIND(:8084) -> SYS_LISTEN(64)  |
;   |    SYS_EPOLL_CREATE1 -> [epfd] -> SYS_EPOLL_CTL(ADD, sfd, EPOLLIN)    |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 2. Event Reactor (.ev_lp -> .nx_ev):                                  |
;   |    SYS_EPOLL_WAIT(epfd, events[32], timeout=-1) -> R12D = ready count |
;   |    R13 = &events[0], R14 = event.data.fd ([R13 + 4])                  |
;   |      +--> if R14 == sfd (.acc_lp):                                    |
;   |      |      SYS_ACCEPT4(NONBLOCK) loop -> EPOLL_CTL_ADD(client_fd)    |
;   |      +--> if R14 != sfd (.proxy_req):                                 |
;   |             SYS_READ(client_fd, io_buf, 4096) -> R15 = req_len        |
;   |             SYS_SOCKET + SYS_CONNECT(127.0.0.1:18084) -> EBX=bk_fd    |
;   |             SYS_WRITE(bk_fd, io_buf, R15)                             |
;   |             .relay_lp: SYS_READ(bk_fd) -> SYS_WRITE(client_fd) -> EOF |
;   |             SYS_CLOSE(bk_fd) -> EPOLL_CTL_DEL(client_fd) -> CLOSE     |
;   +-----------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"
%include "../../lib/net.inc"

section .data
    align 4
    listen_addr: SOCKADDR_IN_ANY 8084   ; 16-byte sockaddr_in (0.0.0.0:8084)
    backend_addr:
        dw AF_INET                      ; sa_family = AF_INET (2)
        dw 0xA446                       ; htons(18084) = 0x46A4 -> LE 0xA446
        db 127, 0, 0, 1                 ; 127.0.0.1 (sin_addr)
        dq 0                            ; 8-byte sin_zero padding
    reuse_val: dd 1                     ; SO_REUSEADDR = 1
    msg_on: db "[+] [OPT Proxy] Reverse Proxy 0.0.0.0:8084 -> 127.0.0.1:18084", 10
    len_on: equ $ - msg_on

section .bss
    sfd:    resq 1                      ; Listening socket fd
    epfd:   resq 1                      ; epoll instance fd
    ev_tmp: resb 12                     ; Packed struct epoll_event (4B events + 8B data)
    events: resb 12 * 32                ; Array of 32 struct epoll_event items
    io_buf: resb 4096                   ; 4 KiB HTTP request/response relay buffer

section .text
global _start
_start:
    mov eax, SYS_SOCKET                 ; RAX = 41 (sys_socket)
    mov edi, AF_INET                    ; RDI = 2 (IPv4)
    mov esi, SOCK_STREAM | SOCK_NONBLOCK ; RSI = TCP + non-blocking listen socket
    xor edx, edx                        ; RDX = 0 (default IPPROTO_TCP)
    syscall                             ; Ring-3 -> Ring-0; RAX = socket fd
    test eax, eax                       ; Negative return = -errno
    js .err
    mov [rel sfd], rax                  ; Save listening fd in .bss

    mov eax, SYS_SETSOCKOPT             ; RAX = 54 (sys_setsockopt)
    mov rdi, [rel sfd]                  ; RDI = sfd
    mov esi, SOL_SOCKET                 ; RSI = 1
    mov edx, SO_REUSEADDR               ; RDX = 2 (allow fast port rebind)
    lea r10, [rel reuse_val]            ; R10 = &1 (4th syscall arg is R10, not RCX!)
    mov r8d, 4                          ; R8 = sizeof(int) = 4
    syscall

    mov eax, SYS_BIND                   ; RAX = 49 (sys_bind)
    mov rdi, [rel sfd]
    lea rsi, [rel listen_addr]          ; RSI = &sockaddr_in(0.0.0.0:8084)
    mov edx, 16                         ; RDX = sizeof(struct sockaddr_in)
    syscall
    test eax, eax
    js .err

    mov eax, SYS_LISTEN                 ; RAX = 50 (sys_listen)
    mov rdi, [rel sfd]
    mov esi, 64                         ; Backlog = 64 pending connections
    syscall

    mov eax, SYS_EPOLL_CREATE1          ; RAX = 291 (sys_epoll_create1)
    xor edi, edi                        ; flags = 0
    syscall
    mov [rel epfd], rax                 ; Save epoll fd

    mov dword [rel ev_tmp], EPOLLIN     ; ev_tmp.events = EPOLLIN (readable)
    mov rax, [rel sfd]
    mov qword [rel ev_tmp + 4], rax     ; ev_tmp.data.fd = sfd
    mov eax, SYS_EPOLL_CTL              ; RAX = 233 (sys_epoll_ctl)
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD              ; op = EPOLL_CTL_ADD (1)
    mov rdx, [rel sfd]                  ; target fd = sfd
    lea r10, [rel ev_tmp]               ; R10 = &ev_tmp
    syscall

    WRITE_FD STDOUT, msg_on, len_on     ; Announce proxy listening on stdout

.ev_lp:
    mov eax, SYS_EPOLL_WAIT             ; RAX = 232 (sys_epoll_wait)
    mov rdi, [rel epfd]
    lea rsi, [rel events]               ; Kernel writes ready events here
    mov edx, 32                         ; maxevents = 32
    mov r10d, -1                        ; timeout = -1 (block until I/O ready)
    syscall
    cmp eax, 0                          ; <= 0 means EINTR or error; retry wait
    jle .ev_lp
    mov r12d, eax                       ; R12D = number of ready events (zero-extends R12)
    lea r13, [rel events]               ; R13 = cursor into ready events[]

.nx_ev:
    test r12d, r12d                     ; Processed all ready events in this batch?
    jz .ev_lp
    mov r14, [r13 + 4]                  ; R14 = ready event.data.fd (at offset +4)
    cmp r14, [rel sfd]                  ; Is this the listening socket?
    jne .proxy_req                      ; No -> handle client HTTP request

.acc_lp:
    mov eax, SYS_ACCEPT4                ; RAX = 288 (sys_accept4)
    mov rdi, [rel sfd]
    xor esi, esi                        ; addr = NULL
    xor edx, edx                        ; addrlen = NULL
    mov r10d, SOCK_NONBLOCK             ; Accepted client fd is non-blocking
    syscall
    test eax, eax                       ; < 0 means EAGAIN (all pending clients accepted)
    js .adv
    mov dword [rel ev_tmp], EPOLLIN     ; Watch client fd for incoming HTTP request
    mov qword [rel ev_tmp + 4], rax     ; ev_tmp.data.fd = new client_fd
    mov rdx, rax                        ; RDX = client_fd
    mov eax, SYS_EPOLL_CTL              ; Register client_fd with epoll
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .acc_lp                         ; Drain accept queue until EAGAIN

.proxy_req:
    mov eax, SYS_READ                   ; RAX = 0 (sys_read) from client_fd
    mov rdi, r14                        ; RDI = client_fd
    lea rsi, [rel io_buf]
    mov edx, 4096                       ; Read up to 4 KiB HTTP request
    syscall
    cmp rax, 0                          ; <= 0 means client closed or error
    jle .cls_cli
    mov r15, rax                        ; req len (saved in callee-safe R15)

    ; Connect to upstream 127.0.0.1:18084
    mov eax, SYS_SOCKET                 ; RAX = 41 (sys_socket) for backend connection
    mov edi, AF_INET
    mov esi, SOCK_STREAM                ; Blocking TCP socket to upstream backend
    xor edx, edx
    syscall
    test eax, eax
    js .cls_cli
    mov ebx, eax                        ; backend fd

    mov eax, SYS_CONNECT                ; RAX = 42 (sys_connect)
    mov edi, ebx                        ; RDI = backend_fd
    lea rsi, [rel backend_addr]         ; RSI = &sockaddr_in(127.0.0.1:18084)
    mov edx, 16
    syscall
    test eax, eax                       ; Connection refused/failed?
    js .cls_bk

    ; Forward request -> relay full response stream until EOF
    mov eax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov edi, ebx                        ; RDI = backend_fd
    lea rsi, [rel io_buf]
    mov rdx, r15                        ; Write exact req_len bytes to upstream
    syscall

.relay_lp:
    mov eax, SYS_READ                   ; Read response chunk from backend_fd
    mov edi, ebx
    lea rsi, [rel io_buf]
    mov edx, 4096
    syscall
    cmp rax, 0                          ; 0 = upstream EOF, < 0 = error
    jle .cls_bk
    mov rdx, rax                        ; RDX = bytes received from backend
    mov eax, SYS_WRITE                  ; Relay chunk back to client_fd
    mov edi, r14d
    lea rsi, [rel io_buf]
    syscall
    jmp .relay_lp                       ; Loop until upstream closes connection

.cls_bk:
    mov eax, SYS_CLOSE                  ; Close backend_fd
    mov edi, ebx
    syscall
.cls_cli:
    mov eax, SYS_EPOLL_CTL              ; Unregister client_fd from epoll interest list
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, r14
    xor r10d, r10d
    syscall
    mov eax, SYS_CLOSE                  ; Close client_fd
    mov edi, r14d
    syscall

.adv:
    add r13, 12                         ; Advance to next 12-byte struct epoll_event
    dec r12d                            ; Decrement remaining ready event count
    jmp .nx_ev
.err:
    EXIT_CODE 1                         ; sys_exit(1) on fatal setup error
