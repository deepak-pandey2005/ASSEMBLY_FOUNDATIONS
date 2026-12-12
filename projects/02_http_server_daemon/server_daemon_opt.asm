; ==============================================================================
; projects/02_http_server_daemon/server_daemon_opt.asm
; High-Concurrency Non-Blocking epoll HTTP/1.1 Server in Pure x86-64 Assembly
; ==============================================================================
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

%include "../common/io_helpers.inc"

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
    mov eax, SYS_SOCKET
    mov edi, AF_INET
    mov esi, SOCK_STREAM | SOCK_NONBLOCK
    xor edx, edx
    syscall
    test eax, eax
    js .fatal
    mov [rel sfd], rax

    ; 2. SO_REUSEADDR
    mov eax, SYS_SETSOCKOPT
    mov rdi, [rel sfd]
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEADDR
    lea r10, [rel reuse_val]
    mov r8d, 4
    syscall

    ; 3. bind + listen(backlog=128)
    mov eax, SYS_BIND
    mov rdi, [rel sfd]
    lea rsi, [rel server_addr]
    mov edx, addr_len
    syscall
    test eax, eax
    js .fatal

    mov eax, SYS_LISTEN
    mov rdi, [rel sfd]
    mov esi, 128
    syscall
    test eax, eax
    js .fatal

    ; 4. epoll_create1(0) + register listening socket
    mov eax, SYS_EPOLL_CREATE1
    xor edi, edi
    syscall
    test eax, eax
    js .fatal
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

    WRITE_FD STDOUT, msg_online, len_online

.event_loop:
    mov eax, SYS_EPOLL_WAIT
    mov rdi, [rel epfd]
    lea rsi, [rel events]
    mov edx, MAX_EVENTS
    mov r10d, -1                        ; block until events arrive
    syscall
    cmp eax, 0
    jle .event_loop

    mov r12d, eax                       ; r12d = nfds
    lea r13, [rel events]               ; r13 = event ptr

.next_event:
    test r12d, r12d
    jz .event_loop

    mov r14, [r13 + 4]                  ; r14 = event.data (fd)
    cmp r14, [rel sfd]
    jne .handle_client

    ; Accept all pending connections on non-blocking listener
.accept_loop:
    mov eax, SYS_ACCEPT4
    mov rdi, [rel sfd]
    xor esi, esi
    xor edx, edx
    mov r10d, SOCK_NONBLOCK
    syscall
    test eax, eax
    js .advance_event                   ; -EAGAIN -> done draining accept queue

    mov dword [rel ev_tmp], EPOLLIN
    mov qword [rel ev_tmp + 4], rax
    mov rdx, rax                        ; client fd
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .accept_loop

.handle_client:
    mov eax, SYS_READ
    mov rdi, r14
    lea rsi, [rel req_buf]
    mov edx, 2047
    syscall
    cmp rax, 0
    jle .close_client

    lea rsi, [rel req_buf]
    mov byte [rsi + rax], 0

    ; Fast 8-byte / 4-byte prefix check instead of byte-by-byte strcmp
    ; "GET / " = 0x202F20544547 (6 bytes)
    mov rax, [rsi]
    shl rax, 16
    shr rax, 16
    mov rbx, 0x0000202F20544547         ; "GET / " little-endian
    cmp rax, rbx
    je .send_html

    ; Check "GET /api/status" (first 8 bytes "GET /api" = 0x6970612F20544547)
    mov rax, [rsi]
    mov rbx, 0x6970612F20544547
    cmp rax, rbx
    jne .send_404
    mov eax, [rsi + 8]
    cmp eax, 0x6174732F                 ; "/sta"
    jne .send_404
    mov eax, [rsi + 12]
    and eax, 0x00FFFFFF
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
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, r14
    xor r10d, r10d
    syscall

    mov eax, SYS_CLOSE
    mov rdi, r14
    syscall

.advance_event:
    add r13, 12
    dec r12d
    jmp .next_event

.fatal:
    EXIT_CODE 1
