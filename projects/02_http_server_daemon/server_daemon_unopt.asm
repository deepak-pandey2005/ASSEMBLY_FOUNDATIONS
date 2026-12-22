; ==============================================================================
; Project: server_daemon_unopt.asm
; Description: Multi-route concurrent HTTP/1.1 Web Server Daemon in pure assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU EXECUTION VISUALIZATION (x86-64 Socket Lifecycle & Syscall ABI)
; ==============================================================================
;
;  Linux x86-64 Syscall ABI: RAX=nr, RDI=a1, RSI=a2, RDX=a3, R10=a4, R8=a5, R9=a6
;  (Note: R10 replaces RCX because SYSCALL hardware overwrites RCX with RIP!)
;
;  +-------------------------------------------------------------------------+
;  | _start:                                                                 |
;  |   SYS_SOCKET(41)     -> RAX = server_fd                                 |
;  |   SYS_SETSOCKOPT(54) -> R10=&reuse_val, R8=4 (SO_REUSEADDR=1)           |
;  |   SYS_BIND(49)       -> RSI=&server_addr (AF_INET, 0x901F=8080, 0.0.0.0)|
;  |   SYS_LISTEN(50)     -> RSI=16 (kernel SYN/accept backlog)              |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== BLOCKING ACCEPT LOOP (.accept_loop) ================+
;  |  SYS_ACCEPT(43, server_fd, NULL, NULL) -> Ring-0 blocks until TCP SYN   |
;  |  Returns RAX = client_fd                                                |
;  |       |                                                                 |
;  |       v                                                                 |
;  |  handle_client:                                                         |
;  |    SYS_READ(0, client_fd, req_buf, 2047) -> RAX = bytes read            |
;  |    matches_prefix(RDI=req_buf, RSI=route):                              |
;  |      - "GET /api/status" -> SYS_WRITE(client_fd, http_200_json)         |
;  |      - "GET / " or "GET /index.html" -> SYS_WRITE(client_fd, 200_html)  |
;  |      - else -> SYS_WRITE(client_fd, http_404)                           |
;  |    SYS_CLOSE(3, client_fd)                                              |
;  +=========================================================================+
;

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/socket.h>
; #include <netinet/in.h>
; #include <unistd.h>
; #include <string.h>
;
; int main(void) {
;     // 1. Create IPv4 TCP stream socket
;     int sfd = socket(AF_INET, SOCK_STREAM, 0);
;
;     // 2. Set SO_REUSEADDR to avoid address-in-use errors
;     int opt = 1;
;     setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
;
;     // 3. Bind to 0.0.0.0:8080
;     struct sockaddr_in addr = {
;         .sin_family = AF_INET,
;         .sin_port = htons(8080),
;         .sin_addr.s_addr = INADDR_ANY
;     };
;     bind(sfd, (struct sockaddr *)&addr, sizeof(addr));
;     listen(sfd, 10);
;     write(1, "[+] Assembly HTTP Server Daemon online at http://0.0.0.0:8080 ...\n", 67);
;
;     // 4. Event loop: accept and route client connections
;     while (1) {
;         int cfd = accept(sfd, NULL, NULL);
;         char req[2048];
;         ssize_t n = read(cfd, req, sizeof(req) - 1);
;         req[n] = '\0';
;
;         if (strncmp(req, "GET / ", 6) == 0 || strncmp(req, "GET /index.html", 15) == 0) {
;             write(cfd, http_200_html, strlen(http_200_html));
;         } else if (strncmp(req, "GET /api/status", 15) == 0) {
;             write(cfd, http_200_json, strlen(http_200_json));
;         } else {
;             write(cfd, http_404, strlen(http_404));
;         }
;         close(cfd);
;     }
;     _exit(0);
; }
; ==============================================================================

section .data
    ; struct sockaddr_in for 0.0.0.0:8080
    align 4
    server_addr:
        dw 2                            ; AF_INET = 2
        dw 0x901F                       ; Port 8080 (htons(8080) = 0x901F)
        dd 0                            ; INADDR_ANY (0.0.0.0)
        dq 0                            ; padding
    addr_len equ $ - server_addr

    ; Socket option: SO_REUSEADDR (level: SOL_SOCKET=1, optname: SO_REUSEADDR=2, val: 1)
    reuse_val dd 1

    ; Route paths
    path_root:   db "GET / ", 0
    path_index:  db "GET /index.html", 0
    path_api:    db "GET /api/status", 0

    ; HTTP Responses
    http_200_html:
        db "HTTP/1.1 200 OK", 13, 10
        db "Content-Type: text/html", 13, 10
        db "Connection: close", 13, 10
        db 13, 10
        db "<!DOCTYPE html><html><body style='font-family:sans-serif;background:#0d1117;color:#58a6ff;padding:40px;'>"
        db "<h1>Assembly Foundations HTTP Server Daemon</h1>"
        db "<p>Running in pure x86-64 Linux Machine Code!</p>"
        db "<ul><li>Architecture: AMD64 CISC</li><li>Kernel: Linux Syscalls</li><li>Zero C Runtime</li></ul>"
        db "</body></html>", 10
    len_200_html equ $ - http_200_html

    http_200_json:
        db "HTTP/1.1 200 OK", 13, 10
        db "Content-Type: application/json", 13, 10
        db "Connection: close", 13, 10
        db 13, 10
        db '{"status":"online","engine":"pure_assembly_x86_64","port":8080}', 10
    len_200_json equ $ - http_200_json

    http_404:
        db "HTTP/1.1 404 Not Found", 13, 10
        db "Content-Type: text/plain", 13, 10
        db "Connection: close", 13, 10
        db 13, 10
        db "404 Not Found - Assembly Foundations Daemon", 10
    len_404 equ $ - http_404

    msg_start: db "[+] Assembly HTTP Server Daemon online at http://0.0.0.0:8080 ...", 10
    len_start: equ $ - msg_start

section .bss
    server_fd: resq 1
    client_fd: resq 1
    req_buf:   resb 2048

section .text
global _start

; ------------------------------------------------------------------------------
; Helper: Check prefix match
; RDI = buffer, RSI = target prefix
; Returns RAX = 1 if match, 0 if no match
; CPU: Byte-by-byte compare using RCX as 64-bit index; terminates on NUL in RSI.
; ------------------------------------------------------------------------------
matches_prefix:
    xor rcx, rcx                        ; RCX = 0 (byte offset)
.loop:
    mov al, [rsi + rcx]                 ; AL = prefix[RCX]
    test al, al                         ; Set RFLAGS.ZF=1 if AL == '\0'
    jz .match                           ; End of prefix -> all chars matched
    cmp al, [rdi + rcx]                 ; Compare prefix[RCX] vs req_buf[RCX]
    jne .nomatch                        ; Mismatch -> return 0
    inc rcx                             ; RCX++
    jmp .loop
.match:
    mov rax, 1                          ; Return 1 (true)
    ret
.nomatch:
    xor rax, rax                        ; Return 0 (false)
    ret

; ------------------------------------------------------------------------------
; Handle Connected HTTP Client
; ------------------------------------------------------------------------------
handle_client:
    ; Read HTTP Request from client_fd
    mov rax, 0                          ; RAX = 0 (sys_read)
    mov rdi, [client_fd]                ; RDI = accepted socket fd
    lea rsi, [req_buf]                  ; RSI = 2048-byte request buffer in .bss
    mov rdx, 2047                       ; RDX = max bytes to read
    syscall                             ; Ring-3 -> Ring-0: read TCP stream into req_buf

    cmp rax, 0                          ; RAX <= 0 means EOF or error
    jle .close_client

    ; Route: /api/status
    lea rdi, [req_buf]
    lea rsi, [path_api]
    call matches_prefix
    test rax, rax                       ; ZF=0 if prefix matched
    jnz .send_json

    ; Route: / or /index.html
    lea rdi, [req_buf]
    lea rsi, [path_root]
    call matches_prefix
    test rax, rax
    jnz .send_html

    lea rdi, [req_buf]
    lea rsi, [path_index]
    call matches_prefix
    test rax, rax
    jnz .send_html

    ; Fallthrough: 404 Not Found
    mov rax, 1                          ; sys_write
    mov rdi, [client_fd]
    lea rsi, [http_404]
    mov rdx, len_404
    syscall
    jmp .close_client

.send_json:
    mov rax, 1                          ; sys_write
    mov rdi, [client_fd]
    lea rsi, [http_200_json]
    mov rdx, len_200_json
    syscall
    jmp .close_client

.send_html:
    mov rax, 1                          ; sys_write
    mov rdi, [client_fd]
    lea rsi, [http_200_html]
    mov rdx, len_200_html
    syscall

.close_client:
    mov rax, 3                          ; RAX = 3 (sys_close)
    mov rdi, [client_fd]                ; RDI = client socket fd
    syscall                             ; Kernel sends TCP FIN and frees fd
    ret

; ------------------------------------------------------------------------------
; Main Server Loop
; ------------------------------------------------------------------------------
_start:
    ; 1. Create TCP Socket: sys_socket(AF_INET=2, SOCK_STREAM=1, 0)
    mov rax, 41                         ; RAX = 41 (sys_socket)
    mov rdi, 2                          ; RDI = AF_INET (IPv4)
    mov rsi, 1                          ; RSI = SOCK_STREAM (TCP)
    xor rdx, rdx                        ; RDX = 0 (default protocol)
    syscall                             ; Returns RAX = socket fd (or -errno)

    cmp rax, 0                          ; Check for negative errno
    jl .fatal_error
    mov [server_fd], rax                ; Persist listening fd in .bss

    ; 2. Enable SO_REUSEADDR: sys_setsockopt(sockfd, SOL_SOCKET=1, SO_REUSEADDR=2, &opt, 4)
    mov rax, 54                         ; RAX = 54 (sys_setsockopt)
    mov rdi, [server_fd]                ; RDI = arg1 (sockfd)
    mov rsi, 1                          ; RSI = arg2 (SOL_SOCKET)
    mov rdx, 2                          ; RDX = arg3 (SO_REUSEADDR)
    lea r10, [reuse_val]                ; R10 = arg4 (&optval; syscall ABI uses R10, not RCX)
    mov r8, 4                           ; R8  = arg5 (sizeof(int) = 4)
    syscall

    ; 3. Bind to 0.0.0.0:8080: sys_bind(sockfd, &server_addr, addr_len)
    mov rax, 49                         ; RAX = 49 (sys_bind)
    mov rdi, [server_fd]
    lea rsi, [server_addr]              ; RSI = pointer to 16-byte sockaddr_in
    mov rdx, addr_len                   ; RDX = 16 bytes
    syscall

    cmp rax, 0
    jl .fatal_error

    ; 4. Listen: sys_listen(sockfd, backlog=16)
    mov rax, 50                         ; RAX = 50 (sys_listen)
    mov rdi, [server_fd]
    mov rsi, 16                         ; RSI = max pending connections in accept queue
    syscall

    ; Print startup banner
    mov rax, 1                          ; sys_write
    mov rdi, 1                          ; stdout
    lea rsi, [msg_start]
    mov rdx, len_start
    syscall

.accept_loop:
    ; 5. Accept Client: sys_accept(server_fd, NULL, NULL)
    mov rax, 43                         ; RAX = 43 (sys_accept)
    mov rdi, [server_fd]
    xor rsi, rsi                        ; RSI = NULL (don't capture client sockaddr)
    xor rdx, rdx                        ; RDX = NULL (don't capture addrlen)
    syscall                             ; Blocks in Ring-0 until client connects; RAX = client_fd

    cmp rax, 0
    jl .accept_loop                     ; Retry on signal/error
    mov [client_fd], rax

    ; Handle request directly and close connection
    call handle_client

    jmp .accept_loop

.fatal_error:
    mov rax, 60                         ; sys_exit
    mov rdi, 1                          ; exit code 1
    syscall
