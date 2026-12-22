; ==============================================================================
; Program: tcp_webserver.asm
; Description: Standalone HTTP/1.1 TCP Web Server written in pure x86-64 assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — TCP/IP Socket Syscall State Machine (Ring-3 <-> Ring-0):
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. sys_socket(41):     AF_INET(2), SOCK_STREAM(1), 0 ──> RAX=server_fd  │
;   │ 2. sys_setsockopt(54): SOL_SOCKET(1), SO_REUSEADDR(2), R10=&val, R8=4   │
;   │ 3. sys_bind(49):       server_fd, &sockaddr_in (port 8080=0x901F BE)    │
;   │ 4. sys_listen(50):     server_fd, backlog=10 (SYN/accept queues)        │
;   │ 5. sys_accept(43):     blocks in Ring-0 until TCP 3-way handshake       │
;   │                        ──> RAX = client_fd                              │
;   │ 6. sys_read(0):        reads HTTP request from client_fd -> req_buf     │
;   │ 7. sys_write(1):       writes HTTP/1.1 200 OK + HTML -> client_fd       │
;   │ 8. sys_close(3) x2:    sends TCP FIN, frees fds ──> sys_exit(0)         │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/socket.h>
; #include <netinet/in.h>
; #include <unistd.h>
; #include <string.h>
;
; static const char http_response[] =
;     "HTTP/1.1 200 OK\r\n"
;     "Content-Type: text/html\r\n"
;     "Connection: close\r\n\r\n"
;     "<h1>Hello from Pure x86-64 Assembly Web Server!</h1>\n";
;
; int main(void) {
;     // 1. Create socket
;     int server_fd = socket(AF_INET, SOCK_STREAM, 0);
;
;     // 2. Bind to 0.0.0.0:8080
;     struct sockaddr_in server_addr;
;     memset(&server_addr, 0, sizeof(server_addr));
;     server_addr.sin_family = AF_INET;
;     server_addr.sin_port = htons(8080); // 0x901F
;     server_addr.sin_addr.s_addr = INADDR_ANY;
;     bind(server_fd, (struct sockaddr *)&server_addr, sizeof(server_addr));
;
;     // 3. Listen
;     listen(server_fd, 10);
;     write(STDOUT_FILENO, "[+] Assembly HTTP Server listening on http://0.0.0.0:8080 ...\n", 60);
;
;     // 4. Accept single connection
;     int client_fd = accept(server_fd, NULL, NULL);
;
;     // 5. Read request and send HTTP response
;     char req_buf[1024];
;     read(client_fd, req_buf, sizeof(req_buf));
;     write(client_fd, http_response, sizeof(http_response) - 1);
;
;     // 6. Close sockets
;     close(client_fd);
;     close(server_fd);
;     _exit(0);
; }
; ==============================================================================

section .data
    ; struct sockaddr_in {
    ;    sa_family_t     sin_family;   // 2 bytes: AF_INET = 2
    ;    in_port_t       sin_port;     // 2 bytes: Port 8080 (0x901F big-endian)
    ;    struct in_addr  sin_addr;     // 4 bytes: INADDR_ANY = 0.0.0.0
    ;    char            sin_zero[8];  // 8 bytes padding
    ; };
    server_addr:
        dw 2                            ; sin_family: AF_INET (2)
        dw 0x901F                       ; sin_port: 8080 in network byte order (htons(8080) = 0x901F)
        dd 0                            ; sin_addr: 0.0.0.0 (INADDR_ANY)
        dq 0                            ; sin_zero padding (8 bytes)
    server_addr_len: equ $ - server_addr
    reuse_val: dd 1

    http_response:
        db "HTTP/1.1 200 OK", 13, 10
        db "Content-Type: text/html", 13, 10
        db "Connection: close", 13, 10
        db 13, 10
        db "<h1>Hello from Pure x86-64 Assembly Web Server!</h1>", 10
    http_len: equ $ - http_response

    msg_listen: db "[+] Assembly HTTP Server listening on http://0.0.0.0:8080 ...", 10
    len_listen: equ $ - msg_listen

section .bss
    server_fd: resq 1
    client_fd: resq 1
    req_buf:   resb 1024

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. CREATE SOCKET: sys_socket(family=AF_INET(2), type=SOCK_STREAM(1), proto=0)
    ; C equivalent: int server_fd = socket(AF_INET, SOCK_STREAM, 0);
    ; --------------------------------------------------------------------------
    mov rax, 41                         ; RAX = SYS_socket (41)
    mov rdi, 2                          ; RDI = AF_INET (2: IPv4)
    mov rsi, 1                          ; RSI = SOCK_STREAM (1: TCP)
    xor rdx, rdx                        ; RDX = 0 (default protocol)
    syscall                             ; Ring-3 -> Ring-0: allocates kernel socket -> RAX=fd or -errno

    cmp rax, 0                          ; Check for -errno (SF=1 if RAX < 0)
    jl  .error                          ; Branch to error exit if socket() failed
    mov [server_fd], rax                ; Store server_fd -> .bss[server_fd]

    ; Set SO_REUSEADDR (level: SOL_SOCKET=1, optname: SO_REUSEADDR=2, val: 1)
    ; sys_setsockopt(sockfd, level, optname, optval, optlen)
    mov rax, 54                         ; RAX = SYS_setsockopt (54)
    mov rdi, [server_fd]                ; RDI = server_fd
    mov rsi, 1                          ; RSI = SOL_SOCKET (1)
    mov rdx, 2                          ; RDX = SO_REUSEADDR (2)
    lea r10, [rel reuse_val]            ; R10 = &reuse_val (4th syscall arg is R10, not RCX!)
    mov r8, 4                           ; R8  = sizeof(int) = 4 (5th syscall arg)
    syscall                             ; Ring-3 -> Ring-0: enables immediate port reuse

    ; --------------------------------------------------------------------------
    ; 2. BIND SOCKET: sys_bind(sockfd, &server_addr, addrlen)
    ; C equivalent: bind(server_fd, (struct sockaddr *)&server_addr, sizeof(server_addr));
    ; --------------------------------------------------------------------------
    mov rax, 49                         ; RAX = SYS_bind (49)
    mov rdi, [server_fd]                ; RDI = server_fd
    mov rsi, server_addr                ; RSI = &sockaddr_in (port 8080 = 0x901F network order)
    mov rdx, server_addr_len            ; RDX = 16 bytes
    syscall                             ; Ring-3 -> Ring-0: binds socket to 0.0.0.0:8080

    cmp rax, 0                          ; Check for -errno (e.g. -EADDRINUSE)
    jl  .error                          ; Branch on failure

    ; --------------------------------------------------------------------------
    ; 3. LISTEN: sys_listen(sockfd, backlog=10)
    ; C equivalent: listen(server_fd, 10);
    ; --------------------------------------------------------------------------
    mov rax, 50                         ; RAX = SYS_listen (50)
    mov rdi, [server_fd]                ; RDI = server_fd
    mov rsi, 10                         ; RSI = backlog (max pending connections = 10)
    syscall                             ; Ring-3 -> Ring-0: marks socket passive LISTEN state

    cmp rax, 0                          ; Check for -errno
    jl  .error

    ; Print listening status to console
    mov rax, 1                          ; RAX = SYS_write (1)
    mov rdi, 1                          ; RDI = STDOUT_FILENO (1)
    mov rsi, msg_listen                 ; RSI = &msg_listen[0]
    mov rdx, len_listen                 ; RDX = 63 bytes
    syscall                             ; Ring-3 -> Ring-0: prints banner to stdout

    ; --------------------------------------------------------------------------
    ; 4. ACCEPT INCOMING CONNECTION: sys_accept(sockfd, NULL, NULL)
    ; C equivalent: int client_fd = accept(server_fd, NULL, NULL);
    ; --------------------------------------------------------------------------
    mov rax, 43                         ; RAX = SYS_accept (43)
    mov rdi, [server_fd]                ; RDI = server_fd
    xor rsi, rsi                        ; RSI = NULL (do not copy client sockaddr)
    xor rdx, rdx                        ; RDX = NULL (addrlen)
    syscall                             ; Ring-3 -> Ring-0: blocks until client connects -> RAX=client_fd

    cmp rax, 0                          ; Check for -errno
    jl  .error
    mov [client_fd], rax                ; Store connected client_fd -> .bss[client_fd]

    ; --------------------------------------------------------------------------
    ; 5. READ HTTP REQUEST: sys_read(client_fd, req_buf, 1024)
    ; C equivalent: read(client_fd, req_buf, 1024);
    ; --------------------------------------------------------------------------
    mov rax, 0                          ; RAX = SYS_read (0)
    mov rdi, [client_fd]                ; RDI = client_fd
    mov rsi, req_buf                    ; RSI = &req_buf[0] (1024B .bss buffer)
    mov rdx, 1024                       ; RDX = max read size
    syscall                             ; Ring-3 -> Ring-0: copies incoming TCP payload -> req_buf

    ; --------------------------------------------------------------------------
    ; 6. WRITE HTTP RESPONSE: sys_write(client_fd, http_response, len)
    ; C equivalent: write(client_fd, http_response, http_len);
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; RAX = SYS_write (1)
    mov rdi, [client_fd]                ; RDI = client_fd
    mov rsi, http_response              ; RSI = &http_response[0]
    mov rdx, http_len                   ; RDX = byte length of HTTP response
    syscall                             ; Ring-3 -> Ring-0: kernel queues TCP segments to client

    ; --------------------------------------------------------------------------
    ; 7. CLOSE CLIENT AND SERVER SOCKETS
    ; C equivalent: close(client_fd); close(server_fd);
    ; --------------------------------------------------------------------------
    mov rax, 3                          ; RAX = SYS_close (3)
    mov rdi, [client_fd]                ; RDI = client_fd
    syscall                             ; Ring-3 -> Ring-0: sends TCP FIN on client socket

    mov rax, 3                          ; RAX = SYS_close (3)
    mov rdi, [server_fd]                ; RDI = server_fd
    syscall                             ; Ring-3 -> Ring-0: releases listening socket

    ; Exit cleanly
    mov rax, 60                         ; RAX = SYS_exit (60)
    xor rdi, rdi                        ; RDI = 0 (status = 0)
    syscall                             ; Ring-3 -> Ring-0: _exit(0)

.error:
    mov rax, 60                         ; RAX = SYS_exit (60)
    mov rdi, 1                          ; RDI = 1 (failure exit code)
    syscall                             ; Ring-3 -> Ring-0: _exit(1)
