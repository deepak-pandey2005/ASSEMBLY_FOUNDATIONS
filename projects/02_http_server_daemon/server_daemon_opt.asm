; ==============================================================================
; projects/02_http_server_daemon/server_daemon_opt.asm
; High-Concurrency Non-Blocking epoll HTTP/1.1 Server in Pure x86-64 Assembly
; ==============================================================================
; CPU EXECUTION VISUALIZATION (O(1) epoll Event Loop & 8-Byte Route Matching)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | Setup: socket(SOCK_NONBLOCK) -> setsockopt -> bind(:8080) -> listen(128)|
;  |        epoll_create1(0) -> epoll_ctl(ADD, sfd, EPOLLIN)                 |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== EVENT LOOP (.event_loop) ===========================+
;  |  SYS_EPOLL_WAIT(232, epfd, &events[64], 64, timeout=-1)                 |
;  |  Kernel wakes process with R12D = nfds ready, R13 = &events[0]          |
;  |                                                                         |
;  |  For each 12-byte epoll_event at [R13]:                                 |
;  |    R14 = [R13 + 4] (data.u64 = fd)                                      |
;  |    +--[ R14 == sfd ]--> Drain accept queue via SYS_ACCEPT4(SOCK_NONBLOCK)|
;  |    |                    until RAX < 0 (-EAGAIN); epoll_ctl(ADD, cfd)    |
;  |    +--[ R14 != sfd ]--> SYS_READ(cfd, req_buf, 2047)                    |
;  |                         64-bit SWAR prefix match (1 CMP vs loop):       |
;  |                           RAX = [req_buf] (8 bytes loaded in 1 cycle)   |
;  |                           "GET / " = 0x202F20544547 (shl/shr 16 mask)   |
;  |                           "GET /api" + "/sta" + "tus" -> 200 JSON       |
;  |                         SYS_WRITE(cfd, response)                        |
;  |                         epoll_ctl(DEL, cfd) -> SYS_CLOSE(cfd)           |
;  |    R13 += 12, R12D--                                                    |
;  +=========================================================================+
;
; Byte-by-Byte struct sockaddr_in (16 bytes) & struct epoll_event (12 bytes):
;
;   sockaddr_in:
;     [0..1]  sin_family = 2 (AF_INET)
;     [2..3]  sin_port   = 0x901F (htons(8080))
;     [4..7]  sin_addr   = 0x00000000 (INADDR_ANY 0.0.0.0)
;     [8..15] sin_zero   = 0
;
;   struct epoll_event (packed on x86-64 = 12 bytes!):
;     [0..3]  events     = EPOLLIN (1)
;     [4..11] data.u64   = fd
; ==============================================================================

%include "../../lib/io.inc"

%define SYS_SOCKET        41
%define SYS_ACCEPT4       288
%define SYS_BIND          49
%define SYS_LISTEN        50
%define SYS_SETSOCKOPT    54
%define SYS_EPOLL_WAIT    232
%define SYS_EPOLL_CTL     233
%define SYS_EPOLL_CREATE1 291

%define AF_INET           2
%define SOCK_STREAM       1
%define SOCK_NONBLOCK     0x800
%define SOL_SOCKET        1
%define SO_REUSEADDR      2
%define EPOLL_CTL_ADD     1
%define EPOLL_CTL_DEL     2
%define EPOLLIN           1
%define MAX_EVENTS        64

section .data
    align 4
    server_addr:
        dw AF_INET
        dw 0x901F                       ; htons(8080)
        dd 0                            ; 0.0.0.0
        dq 0
    addr_len equ $ - server_addr
    reuse_val dd 1

    http_200_html:
        db "HTTP/1.1 200 OK", 13, 10
        db "Content-Type: text/html", 13, 10
        db "Connection: close", 13, 10, 13, 10
        db "<!DOCTYPE html><html><body><h1>Assembly Foundations HTTP Server Daemon</h1><p>epoll O(1) Async Engine</p></body></html>", 10
    len_200_html equ $ - http_200_html

    http_200_json:
        db "HTTP/1.1 200 OK", 13, 10
        db "Content-Type: application/json", 13, 10
        db "Connection: close", 13, 10, 13, 10
        db '{"status":"online","engine":"pure_assembly_x86_64_epoll","port":8080}', 10
    len_200_json equ $ - http_200_json

    http_404:
        db "HTTP/1.1 404 Not Found", 13, 10
        db "Content-Type: text/plain", 13, 10
        db "Connection: close", 13, 10, 13, 10
        db "404 Not Found - Assembly Foundations Daemon", 10
    len_404 equ $ - http_404

    msg_online: db "[+] [OPT epoll] HTTP Server online at http://0.0.0.0:8080 ...", 10
    len_online  equ $ - msg_online

section .bss
    sfd:        resq 1
    epfd:       resq 1
    ev_tmp:     resb 12                 ; struct epoll_event (12 bytes)
    events:     resb 12 * MAX_EVENTS
    req_buf:    resb 2048

section .text
global _start

_start:
    ; 1. Non-blocking TCP socket: socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0)
    mov eax, SYS_SOCKET                 ; 32-bit write zero-extends RAX = 41
    mov edi, AF_INET                    ; RDI = 2 (IPv4)
    mov esi, SOCK_STREAM | SOCK_NONBLOCK ; RSI = 0x801 (non-blocking TCP)
    xor edx, edx                        ; RDX = 0 (protocol)
    syscall                             ; Ring-3 -> Ring-0: create socket
    test eax, eax                       ; Sets SF=1 if RAX < 0 (-errno)
    js .fatal                           ; Jump if Sign Flag set
    mov [rel sfd], rax                  ; Save listening socket fd

    ; 2. SO_REUSEADDR
    mov eax, SYS_SETSOCKOPT             ; RAX = 54
    mov rdi, [rel sfd]                  ; RDI = sfd
    mov esi, SOL_SOCKET                 ; RSI = 1 (zero-extended 32->64 bits)
    mov edx, SO_REUSEADDR               ; RDX = 2
    lea r10, [rel reuse_val]            ; R10 = &reuse_val (syscall arg4)
    mov r8d, 4                          ; R8  = 4 (syscall arg5)
    syscall

    ; 3. bind + listen(backlog=128)
    mov eax, SYS_BIND                   ; RAX = 49
    mov rdi, [rel sfd]
    lea rsi, [rel server_addr]          ; RSI = &sockaddr_in
    mov edx, addr_len                   ; RDX = 16
    syscall
    test eax, eax
    js .fatal

    mov eax, SYS_LISTEN                 ; RAX = 50
    mov rdi, [rel sfd]
    mov esi, 128                        ; Backlog = 128
    syscall
    test eax, eax
    js .fatal

    ; 4. epoll_create1(0) + register listening socket
    mov eax, SYS_EPOLL_CREATE1          ; RAX = 291
    xor edi, edi                        ; flags = 0
    syscall
    test eax, eax
    js .fatal
    mov [rel epfd], rax                 ; Save epoll instance fd

    mov dword [rel ev_tmp], EPOLLIN     ; ev_tmp.events = EPOLLIN (1)
    mov rax, [rel sfd]
    mov qword [rel ev_tmp + 4], rax     ; ev_tmp.data.u64 = sfd
    mov eax, SYS_EPOLL_CTL              ; RAX = 233
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD              ; op = ADD (1)
    mov rdx, [rel sfd]
    lea r10, [rel ev_tmp]               ; R10 = &ev_tmp
    syscall

    WRITE_FD STDOUT, msg_online, len_online

.event_loop:
    mov eax, SYS_EPOLL_WAIT             ; RAX = 232
    mov rdi, [rel epfd]
    lea rsi, [rel events]               ; RSI = &events[0] array
    mov edx, MAX_EVENTS                 ; RDX = 64 max events
    mov r10d, -1                        ; timeout = -1 (block indefinitely in Ring-0)
    syscall                             ; Returns RAX = number of ready fds (nfds)
    cmp eax, 0
    jle .event_loop

    mov r12d, eax                       ; R12D = nfds remaining (zero-extends R12)
    lea r13, [rel events]               ; R13 = pointer to current 12-byte epoll_event

.next_event:
    test r12d, r12d                     ; nfds == 0?
    jz .event_loop                      ; All ready events processed -> wait again

    mov r14, [r13 + 4]                  ; R14 = events[i].data.u64 (ready fd)
    cmp r14, [rel sfd]                  ; Is it the listening socket?
    jne .handle_client

    ; Accept all pending connections on non-blocking listener
.accept_loop:
    mov eax, SYS_ACCEPT4                ; RAX = 288
    mov rdi, [rel sfd]
    xor esi, esi                        ; addr = NULL
    xor edx, edx                        ; addrlen = NULL
    mov r10d, SOCK_NONBLOCK             ; Inherit O_NONBLOCK on accepted client fd
    syscall                             ; Returns client_fd or -EAGAIN
    test eax, eax
    js .advance_event                   ; -EAGAIN (SF=1) -> done draining accept queue

    mov dword [rel ev_tmp], EPOLLIN     ; Register new client_fd for EPOLLIN
    mov qword [rel ev_tmp + 4], rax     ; ev_tmp.data.u64 = client_fd
    mov rdx, rax                        ; RDX = client_fd
    mov eax, SYS_EPOLL_CTL              ; RAX = 233
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .accept_loop

.handle_client:
    mov eax, SYS_READ                   ; RAX = 0
    mov rdi, r14                        ; RDI = client_fd
    lea rsi, [rel req_buf]
    mov edx, 2047
    syscall
    cmp rax, 0                          ; EOF or error?
    jle .close_client

    lea rsi, [rel req_buf]
    mov byte [rsi + rax], 0             ; NUL-terminate request buffer

    ; Fast 8-byte / 4-byte prefix check instead of byte-by-byte strcmp
    ; "GET / " = 0x202F20544547 (6 bytes)
    mov rax, [rsi]                      ; Load first 8 bytes of HTTP request in 1 mov
    shl rax, 16                         ; Discard upper 2 bytes (bytes 6..7)
    shr rax, 16                         ; Zero-extend lower 6 bytes back to bits 0..47
    mov rbx, 0x0000202F20544547         ; "GET / " little-endian
    cmp rax, rbx                        ; Single 64-bit CMP replaces 6-iter loop
    je .send_html

    ; Check "GET /api/status" (first 8 bytes "GET /api" = 0x6970612F20544547)
    mov rax, [rsi]                      ; Reload first 8 bytes
    mov rbx, 0x6970612F20544547         ; "GET /api" little-endian
    cmp rax, rbx
    jne .send_404
    mov eax, [rsi + 8]                  ; Load bytes 8..11 ("/sta")
    cmp eax, 0x6174732F                 ; "/sta"
    jne .send_404
    mov eax, [rsi + 12]                 ; Load bytes 12..15 ("tus?")
    and eax, 0x00FFFFFF                 ; Mask out byte 15 (keep 3 bytes "tus")
    cmp eax, 0x00737574                 ; "tus"
    je .send_json

.send_404:
    WRITE_FD r14d, http_404, len_404
    jmp .close_client

.send_html:
    WRITE_FD r14d, http_200_html, len_200_html
    jmp .close_client

.send_json:
    WRITE_FD r14d, http_200_json, len_200_json

.close_client:
    mov eax, SYS_EPOLL_CTL              ; RAX = 233
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL              ; Remove client_fd from epoll interest list
    mov rdx, r14
    xor r10d, r10d
    syscall

    mov eax, SYS_CLOSE                  ; RAX = 3
    mov rdi, r14                        ; Close client_fd
    syscall

.advance_event:
    add r13, 12                         ; Advance to next 12-byte struct epoll_event
    dec r12d                            ; nfds--
    jmp .next_event

.fatal:
    EXIT_CODE 1
