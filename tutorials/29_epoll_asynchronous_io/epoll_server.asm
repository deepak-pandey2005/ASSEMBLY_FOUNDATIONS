; ==============================================================================
; Program: epoll_server.asm
; Description: Asynchronous, event-driven TCP Echo Server using Linux epoll
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/epoll.h>
; #include <sys/socket.h>
; #include <netinet/in.h>
; #include <fcntl.h>
; #include <unistd.h>
;
; int main(void) {
;     int server_fd = socket(AF_INET, SOCK_STREAM, 0);
;     int opt = 1;
;     setsockopt(server_fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
;     fcntl(server_fd, F_SETFL, fcntl(server_fd, F_GETFL, 0) | O_NONBLOCK);
;
;     struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(9090), .sin_addr.s_addr = 0 };
;     bind(server_fd, (struct sockaddr *)&addr, sizeof(addr));
;     listen(server_fd, 128);
;
;     int epoll_fd = epoll_create1(0);
;     struct epoll_event ev = { .events = EPOLLIN, .data.fd = server_fd };
;     epoll_ctl(epoll_fd, EPOLL_CTL_ADD, server_fd, &ev);
;
;     struct epoll_event events[16];
;     while (1) {
;         int nfds = epoll_wait(epoll_fd, events, 16, 5000);
;         for (int i = 0; i < nfds; i++) {
;             if (events[i].data.fd == server_fd) {
;                 int client_fd = accept(server_fd, NULL, NULL);
;                 fcntl(client_fd, F_SETFL, fcntl(client_fd, F_GETFL, 0) | O_NONBLOCK);
;                 struct epoll_event client_ev = { .events = EPOLLIN, .data.fd = client_fd };
;                 epoll_ctl(epoll_fd, EPOLL_CTL_ADD, client_fd, &client_ev);
;             } else {
;                 char buf[1024];
;                 int fd = events[i].data.fd;
;                 ssize_t n = read(fd, buf, sizeof(buf));
;                 if (n <= 0) {
;                     epoll_ctl(epoll_fd, EPOLL_CTL_DEL, fd, NULL);
;                     close(fd);
;                 } else {
;                     write(fd, "[Echo]: ", 8);
;                     write(fd, buf, n);
;                 }
;             }
;         }
;     }
; }
; ==============================================================================
;
; CPU & KERNEL EPOLL EVENT-LOOP EXECUTION VISUALIZATION:
;
;   User Space (.bss / Registers)           Kernel Space (struct eventpoll)
;   +----------------------------------+    +--------------------------------+
;   | 1. socket(AF_INET, SOCK_STREAM)  |===>| Creates server_fd + TCP socket |
;   |    bind(0.0.0.0:9090) + listen() |    | O_NONBLOCK set via fcntl()     |
;   | 2. epoll_create1(0)              |===>| Allocates RB-tree (interest)   |
;   | 3. epoll_ctl(ADD, server_fd)     |===>| Inserts server_fd into RB-tree |
;   +----------------------------------+    +--------------------------------+
;                    |                                      |
;                    v                                      v
;   .event_loop:
;   +----------------------------------+    +--------------------------------+
;   | RAX=232 (sys_epoll_wait)         |===>| If ready-list empty: thread    |
;   | RDI=epoll_fd, RSI=events_arr     |    | sleeps until NIC/TCP event or  |
;   | RDX=16, R10=5000ms               |    | 5000ms timer expires.          |
;   +----------------------------------+    +--------------------------------+
;                    ^                                      |
;                    |  RAX = nfds (ready count)            | copies N*12B
;   +----------------------------------+                    | events_arr
;   | R12 = nfds, R13 = idx (0..nfds-1)|<-------------------+
;   | R14 = &events_arr[R13 * 12]      |
;   |   +0 (4B): events (EBX)          |  Packed 12-byte struct epoll_event
;   |   +4 (8B): data.fd (R15)         |  (x86-64 Linux ABI uses packed!)
;   |                                  |
;   | R15 == server_fd?                |
;   |   |-- YES -> sys_accept() -> set_nonblocking -> epoll_ctl(ADD, client)
;   |   +-- NO  -> sys_read(R15, io_buf, 1024)
;   |                |-- RAX <= 0 -> epoll_ctl(DEL, R15) + sys_close(R15)
;   |                +-- RAX > 0  -> sys_write("[Echo]: ") + sys_write(buf)
;   +----------------------------------+
; ==============================================================================

section .data
    ; struct sockaddr_in for 0.0.0.0:9090 (16 bytes total)
    align 4
    server_addr:
        dw 2                            ; sin_family: AF_INET = 2
        dw 0x8223                       ; sin_port: 9090 in network byte order (htons(9090)=0x2382 -> LE 0x8223)
        dd 0                            ; sin_addr: INADDR_ANY (0.0.0.0 = listen on all NICs)
        dq 0                            ; sin_zero: 8-byte padding to match struct sockaddr (16B)
    addr_len equ $ - server_addr        ; 16 bytes

    reuse_val dd 1                      ; int optval = 1 for SO_REUSEADDR

    msg_listen: db "[+] epoll Event-Driven Server listening on port 9090 ...", 10
    len_listen: equ $ - msg_listen

    echo_prefix: db "[Echo]: "
    len_echo_prefix: equ $ - echo_prefix

    MAX_EVENTS equ 16                   ; Max events drained per epoll_wait() syscall

    ; struct epoll_event layout on x86-64 Linux is __attribute__((packed)):
    ;   offset +0 (4 bytes): uint32_t events (bitmask, EPOLLIN = 0x00000001)
    ;   offset +4 (8 bytes): epoll_data_t data (64-bit user data / fd)
    EPOLLIN equ 1
    EPOLL_CTL_ADD equ 1
    EPOLL_CTL_DEL equ 2

section .bss
    server_fd:  resq 1                  ; Listening socket file descriptor
    epoll_fd:   resq 1                  ; epoll instance file descriptor

    ; Event structure for epoll_ctl registration (12 bytes packed)
    align 4
    ev_reg:
        resd 1                          ; +0: uint32_t events
        resq 1                          ; +4: epoll_data_t (FD or pointer)

    ; Event array populated by kernel during epoll_wait (16 * 12 bytes = 192 bytes)
    align 4
    events_arr: resb 192

    io_buf:     resb 1024               ; 1 KiB scratch buffer for client socket read/echo

section .text
global _start

; ------------------------------------------------------------------------------
; Helper: Set a File Descriptor to Non-Blocking (O_NONBLOCK)
; Input:  RDI = file descriptor
; Clobbers: RAX, RCX, RDX, RSI, R11 (via syscall); preserves RBX (callee-saved)
; ------------------------------------------------------------------------------
set_nonblocking:
    push rbx                            ; Save callee-saved RBX on stack (16B alignment note: leaf helper)
    mov rbx, rdi                        ; Preserve fd in RBX across syscalls

    ; 1. Get current file status flags: sys_fcntl(fd, F_GETFL=3)
    mov rax, 72                         ; Syscall #72: sys_fcntl
    mov rdi, rbx                        ; Arg0 (RDI): fd
    mov rsi, 3                          ; Arg1 (RSI): F_GETFL (3)
    syscall                             ; Returns current flags in RAX

    ; 2. Set O_NONBLOCK (0x800) bit in flags
    or rax, 0x800                       ; O_NONBLOCK = 2048 (0x800); RAX |= 0x800
    mov rdx, rax                        ; Arg2 (RDX): updated flags for F_SETFL

    ; 3. Commit updated flags: sys_fcntl(fd, F_SETFL=4, flags)
    mov rax, 72                         ; Syscall #72: sys_fcntl
    mov rdi, rbx                        ; Arg0 (RDI): fd
    mov rsi, 4                          ; Arg1 (RSI): F_SETFL (4)
    syscall                             ; Kernel updates struct file->f_flags

    pop rbx                             ; Restore callee-saved RBX
    ret                                 ; Pop return address into RIP

; ------------------------------------------------------------------------------
; Main Program Entry Point
; ------------------------------------------------------------------------------
_start:
    ; --------------------------------------------------------------------------
    ; 1. CREATE LISTENING TCP SOCKET
    ; --------------------------------------------------------------------------
    mov rax, 41                         ; Syscall #41: sys_socket
    mov rdi, 2                          ; Arg0 (RDI): AF_INET (IPv4)
    mov rsi, 1                          ; Arg1 (RSI): SOCK_STREAM (TCP)
    xor rdx, rdx                        ; Arg2 (RDX): protocol = 0 (default TCP)
    syscall                             ; Returns socket fd in RAX (or -errno)

    cmp rax, 0                          ; Check for syscall error (RAX < 0)
    jl .fatal                           ; Abort if socket() failed
    mov [server_fd], rax                ; Store listening fd in .bss

    ; Enable SO_REUSEADDR so rapid restarts don't hit EADDRINUSE (TIME_WAIT)
    mov rax, 54                         ; Syscall #54: sys_setsockopt
    mov rdi, [server_fd]                ; Arg0 (RDI): sockfd
    mov rsi, 1                          ; Arg1 (RSI): SOL_SOCKET (1)
    mov rdx, 2                          ; Arg2 (RDX): SO_REUSEADDR (2)
    lea r10, [reuse_val]                ; Arg3 (R10): &optval (Linux syscall ABI uses R10, not RCX!)
    mov r8, 4                           ; Arg4 (R8):  optlen = sizeof(int) = 4
    syscall

    ; Bind socket to 0.0.0.0:9090
    mov rax, 49                         ; Syscall #49: sys_bind
    mov rdi, [server_fd]                ; Arg0 (RDI): sockfd
    lea rsi, [server_addr]              ; Arg1 (RSI): const struct sockaddr *addr
    mov rdx, addr_len                   ; Arg2 (RDX): socklen_t addrlen (16)
    syscall

    cmp rax, 0                          ; Check bind() result
    jl .fatal                           ; Abort on bind failure

    ; Transition socket to passive listening state (SYN + accept queues)
    mov rax, 50                         ; Syscall #50: sys_listen
    mov rdi, [server_fd]                ; Arg0 (RDI): sockfd
    mov rsi, 32                         ; Arg1 (RSI): backlog = 32 pending connections
    syscall

    ; Set listening socket to non-blocking so accept() never stalls the event loop
    mov rdi, [server_fd]                ; Arg0 (RDI): server_fd
    call set_nonblocking                ; Call helper

    ; --------------------------------------------------------------------------
    ; 2. CREATE EPOLL INSTANCE: sys_epoll_create1(flags=0)
    ; Syscall: 291
    ; --------------------------------------------------------------------------
    mov rax, 291                        ; Syscall #291: sys_epoll_create1
    xor rdi, rdi                        ; Arg0 (RDI): flags = 0
    syscall                             ; Kernel allocates eventpoll struct; returns epoll_fd

    cmp rax, 0                          ; Check for error
    jl .fatal
    mov [epoll_fd], rax                 ; Save epoll_fd in .bss

    ; --------------------------------------------------------------------------
    ; 3. REGISTER LISTENING SOCKET WITH EPOLL
    ; sys_epoll_ctl(epfd, EPOLL_CTL_ADD=1, fd, &ev)
    ; Syscall: 233
    ; --------------------------------------------------------------------------
    mov dword [ev_reg], EPOLLIN         ; ev.events = EPOLLIN (readable = incoming connection)
    mov rax, [server_fd]                ; Load server_fd
    mov qword [ev_reg + 4], rax         ; ev.data.fd = server_fd (at packed offset +4)

    mov rax, 233                        ; Syscall #233: sys_epoll_ctl
    mov rdi, [epoll_fd]                 ; Arg0 (RDI): epfd
    mov rsi, EPOLL_CTL_ADD              ; Arg1 (RSI): op = EPOLL_CTL_ADD (1)
    mov rdx, [server_fd]                ; Arg2 (RDX): target fd
    lea r10, [ev_reg]                   ; Arg3 (R10): struct epoll_event *event
    syscall

    cmp rax, 0                          ; Verify registration succeeded
    jl .fatal

    ; Print startup banner to stdout
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): stdout (1)
    lea rsi, [msg_listen]               ; Arg1 (RSI): banner string
    mov rdx, len_listen                 ; Arg2 (RDX): length
    syscall

    ; --------------------------------------------------------------------------
    ; 4. ASYNCHRONOUS EVENT LOOP
    ; Uses callee-saved registers R12-R15 to preserve loop state across syscalls.
    ; --------------------------------------------------------------------------
.event_loop:
    ; sys_epoll_wait(epfd, events, maxevents, timeout_ms=5000)
    ; Syscall: 232
    mov rax, 232                        ; Syscall #232: sys_epoll_wait
    mov rdi, [epoll_fd]                 ; Arg0 (RDI): epfd
    lea rsi, [events_arr]               ; Arg1 (RSI): output buffer for ready events
    mov rdx, MAX_EVENTS                 ; Arg2 (RDX): maxevents = 16
    mov r10, 5000                       ; Arg3 (R10): timeout = 5000 ms (5s)
    syscall                             ; Blocks in kernel until >=1 FD ready or timeout

    cmp rax, 0                          ; RAX = number of ready FDs (0 = timeout, <0 = EINTR/err)
    jle .event_loop                     ; On timeout or signal interrupt, re-enter epoll_wait

    mov r12, rax                        ; R12 = nfds (total ready events returned)
    xor r13, r13                        ; R13 = loop index i = 0

.process_events:
    cmp r13, r12                        ; Have we processed all nfds events (i >= nfds)?
    jge .event_loop                     ; Yes -> return to epoll_wait

    ; Calculate pointer to events_arr[r13] (each packed struct epoll_event is 12 bytes)
    ; Byte offset = r13 * 12
    mov rax, r13                        ; RAX = index i
    imul rax, 12                        ; RAX = i * 12 (signed 64-bit multiply)
    lea r14, [events_arr + rax]         ; R14 = &events_arr[i]

    mov ebx, dword [r14]                ; EBX = events_arr[i].events (32-bit zero-extended into RBX)
    mov r15, qword [r14 + 4]            ; R15 = events_arr[i].data.fd (at packed offset +4)

    ; Dispatch: is the ready FD the listening server_fd or a connected client_fd?
    cmp r15, [server_fd]                ; Compare ready FD against server_fd
    je .handle_new_connection           ; Match -> incoming TCP connection ready to accept()

    ; Otherwise, it is an active client socket with incoming data or EOF!
    jmp .handle_client_data

.handle_new_connection:
    ; Accept incoming client connection: sys_accept(server_fd, NULL, NULL)
    mov rax, 43                         ; Syscall #43: sys_accept
    mov rdi, [server_fd]                ; Arg0 (RDI): listening sockfd
    xor rsi, rsi                        ; Arg1 (RSI): addr = NULL
    xor rdx, rdx                        ; Arg2 (RDX): addrlen = NULL
    syscall                             ; Returns new client_fd in RAX (or -EAGAIN)

    cmp rax, 0                          ; Check if accept succeeded
    jl .next_event                      ; Non-blocking accept returned EAGAIN/EWOULDBLOCK -> skip

    mov rdi, rax                        ; RDI = client_fd
    call set_nonblocking                ; Make client_fd non-blocking (note: RDI preserved by helper)

    ; Add new client_fd to epoll interest list
    mov dword [ev_reg], EPOLLIN         ; Monitor client_fd for incoming data (EPOLLIN)
    mov qword [ev_reg + 4], rdi         ; user data = client_fd

    mov rax, 233                        ; Syscall #233: sys_epoll_ctl
    mov rsi, EPOLL_CTL_ADD              ; Arg1 (RSI): EPOLL_CTL_ADD (1)
    mov rdx, rdi                        ; Arg2 (RDX): client_fd (before RDI is overwritten)
    mov rdi, [epoll_fd]                 ; Arg0 (RDI): epoll_fd
    lea r10, [ev_reg]                   ; Arg3 (R10): &ev_reg
    syscall
    jmp .next_event                     ; Advance to next ready event

.handle_client_data:
    ; Read incoming data from non-blocking client: sys_read(client_fd, io_buf, 1024)
    mov rax, 0                          ; Syscall #0: sys_read
    mov rdi, r15                        ; Arg0 (RDI): client_fd (saved in R15)
    lea rsi, [io_buf]                   ; Arg1 (RSI): destination buffer
    mov rdx, 1024                       ; Arg2 (RDX): max bytes to read
    syscall                             ; Returns bytes read in RAX (0 = EOF, <0 = error)

    cmp rax, 0                          ; Check for EOF or read error
    jle .close_client                   ; Client closed connection (0) or error (<0) -> cleanup

    mov rbx, rax                        ; Save bytes_read in callee-saved RBX

    ; Echo prefix back to client: sys_write(client_fd, echo_prefix, len_echo_prefix)
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, r15                        ; Arg0 (RDI): client_fd
    lea rsi, [echo_prefix]              ; Arg1 (RSI): "[Echo]: "
    mov rdx, len_echo_prefix            ; Arg2 (RDX): 8 bytes
    syscall

    ; Echo payload back to client: sys_write(client_fd, io_buf, bytes_read)
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, r15                        ; Arg0 (RDI): client_fd
    lea rsi, [io_buf]                   ; Arg1 (RSI): data buffer
    mov rdx, rbx                        ; Arg2 (RDX): bytes_read
    syscall

    jmp .next_event                     ; Advance to next ready event

.close_client:
    ; Remove client_fd from epoll RB-tree before closing it
    mov rax, 233                        ; Syscall #233: sys_epoll_ctl
    mov rdi, [epoll_fd]                 ; Arg0 (RDI): epfd
    mov rsi, EPOLL_CTL_DEL              ; Arg1 (RSI): EPOLL_CTL_DEL (2)
    mov rdx, r15                        ; Arg2 (RDX): client_fd
    xor r10, r10                        ; Arg3 (R10): event = NULL (ignored for DEL)
    syscall

    mov rax, 3                          ; Syscall #3: sys_close
    mov rdi, r15                        ; Arg0 (RDI): client_fd
    syscall                             ; Kernel releases socket & file descriptor

.next_event:
    inc r13                             ; i++
    jmp .process_events                 ; Loop to next ready event

.fatal:
    mov rax, 60                         ; Syscall #60: sys_exit
    mov rdi, 1                          ; Arg0 (RDI): exit status 1 (failure)
    syscall
