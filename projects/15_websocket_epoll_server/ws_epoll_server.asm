; ==============================================================================
; projects/15_websocket_epoll_server/ws_epoll_server.asm
; Full RFC 6455 WebSocket Server in Pure x86-64 Assembly:
;   - Non-blocking epoll event loop (port 8081)
;   - Full SHA-1 (80-round FIPS 180-4) + Base64 Sec-WebSocket-Accept handshake
;   - AVX2 vpbroadcastd + vpxor masked frame decoder & echo responder
; ==============================================================================
;
; CPU EXECUTION, EPOLL EVENT LOOP & CRYPTO/SIMD PIPELINE:
; +--------------------------------------------------------------------------+
; | 1. NON-BLOCKING TCP SOCKET + EPOLL SETUP (Ring-3 -> Ring-0 Syscalls)     |
; |    SYS_SOCKET(SOCK_STREAM|SOCK_NONBLOCK) -> SYS_SETSOCKOPT(SO_REUSEADDR) |
; |    SYS_BIND(0.0.0.0:8081) -> SYS_LISTEN -> SYS_EPOLL_CREATE1             |
; |    SYS_EPOLL_CTL(ADD, sfd, EPOLLIN)                                      |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. EPOLL EVENT LOOP (.ev_loop)                                           |
; |    SYS_EPOLL_WAIT(epfd, events[32], -1) -> returns ready count in eax    |
; |    For each 12-byte epoll_event ([+0:events, +4:fd]):                    |
; |      fd == sfd  -> SYS_ACCEPT4(SOCK_NONBLOCK) loop + EPOLL_CTL_ADD       |
; |      fd != sfd  -> SYS_READ(req_buf)                                     |
; |        - Starts with "GET " -> .do_handshake:                            |
; |            key + GUID (60B) -> sha1_hash (80 rounds, bswap, rol)         |
; |            -> b64_encode_20 (28B) -> SYS_WRITE(HTTP/1.1 101)             |
; |        - Binary WS frame -> AVX2 unmask:                                 |
; |            vpbroadcastd ymm15, [mask] -> vpxor ymm0, ymm0, ymm15         |
; |            -> vzeroupper -> SYS_WRITE(0x81, len, unmasked echo)          |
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

%define AF_INET       2
%define SOCK_STREAM   1
%define SOCK_NONBLOCK 0x800
%define SOL_SOCKET    1
%define SO_REUSEADDR  2
%define EPOLL_CTL_ADD 1
%define EPOLL_CTL_DEL 2
%define EPOLLIN       1
%define MAX_EVENTS    32

section .data
    align 4
    srv_addr:
        dw AF_INET
        dw 0x911F                       ; htons(8081) = 0x1F91 -> LE 0x911F
        dd 0                            ; 0.0.0.0
        dq 0
    reuse_val: dd 1

    ws_guid:    db "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    ws_guid_len equ $ - ws_guid

    hdr_key:    db "Sec-WebSocket-Key: "
    hdr_key_len equ $ - hdr_key

    b64_tbl:    db "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

    http_101_pre:
        db "HTTP/1.1 101 Switching Protocols", 13, 10
        db "Upgrade: websocket", 13, 10
        db "Connection: Upgrade", 13, 10
        db "Sec-WebSocket-Accept: "
    len_101_pre equ $ - http_101_pre
    http_101_end: db 13, 10, 13, 10

    msg_online: db "[+] [OPT epoll WS] WebSocket server listening on 0.0.0.0:8081", 10
    len_online: equ $ - msg_online

section .bss
    sfd:        resq 1
    epfd:       resq 1
    ev_tmp:     resb 12
    events:     resb 12 * MAX_EVENTS
    req_buf:    resb 2048
    sha_in:     resb 128
    sha_w:      resd 80
    sha_digest: resb 20
    accept_b64: resb 32
    resp_buf:   resb 256
    ws_out:     resb 2048

section .text
global _start

_start:
    ; 32-bit writes (eax, edi, esi, edx) zero-extend upper 32 bits of 64-bit registers
    mov eax, SYS_SOCKET                 ; rax = 41 (__NR_socket)
    mov edi, AF_INET                    ; rdi = 2 (IPv4)
    mov esi, SOCK_STREAM | SOCK_NONBLOCK ; non-blocking TCP socket
    xor edx, edx                        ; Arg3 (RDX) = 0 (default TCP protocol); clears ZF=1, CF=0, OF=0
    syscall                             ; Ring-3 -> Ring-0; returns sfd or -errno
    test eax, eax                       ; SF=1 if error
    js .fatal                           ; Branch if SF=1 (socket() returned -errno)
    mov [rel sfd], rax                  ; save listening socket fd

    mov eax, SYS_SETSOCKOPT             ; enable SO_REUSEADDR to avoid TIME_WAIT bind failure
    mov rdi, [rel sfd]                  ; Arg1 (RDI) = listening socket fd from RIP-relative [sfd]
    mov esi, SOL_SOCKET                 ; Arg2 (RSI) = 1 (socket-level option), zero-extended
    mov edx, SO_REUSEADDR               ; Arg3 (RDX) = 2 (allow local address reuse), zero-extended
    lea r10, [rel reuse_val]            ; 4th syscall arg uses r10
    mov r8d, 4                          ; Arg5 (R8) = sizeof(int) = 4 bytes, zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_setsockopt; clobbers RCX,R11,RAX

    mov eax, SYS_BIND                   ; bind to 0.0.0.0:8081
    mov rdi, [rel sfd]                  ; Arg1 (RDI) = listening socket fd
    lea rsi, [rel srv_addr]             ; Arg2 (RSI) = RIP-relative sockaddr_in struct (16B)
    mov edx, 16                         ; Arg3 (RDX) = sizeof(sockaddr_in) = 16, zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_bind; returns 0 or -errno in RAX
    test eax, eax                       ; Test return status (sets SF=1 if < 0)
    js .fatal                           ; Exit(1) if bind failed (e.g. EADDRINUSE)

    mov eax, SYS_LISTEN                 ; backlog = 64
    mov rdi, [rel sfd]                  ; Arg1 (RDI) = bound socket fd
    mov esi, 64                         ; Arg2 (RSI) = pending connection backlog (64), zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_listen; marks socket passive
    test eax, eax                       ; Sets SF=1 if listen() returned < 0
    js .fatal                           ; Exit(1) on error

    mov eax, SYS_EPOLL_CREATE1          ; create kernel epoll instance
    xor edi, edi                        ; Arg1 (RDI) = 0 (flags); zeroing idiom clears RFLAGS
    syscall                             ; Ring-3 -> Ring-0 sys_epoll_create1(0); returns epfd in RAX
    test eax, eax                       ; Check epfd >= 0 (updates SF/ZF)
    js .fatal                           ; Exit(1) if epoll_create1 failed
    mov [rel epfd], rax                 ; Store epoll fd in RIP-relative .bss [epfd]

    ; Register listening socket sfd with epoll (struct epoll_event: 4B events + 8B data)
    mov dword [rel ev_tmp], EPOLLIN     ; ev_tmp.events = EPOLLIN (1) at offset +0
    mov rax, [rel sfd]                  ; Load 64-bit listening fd into RAX
    mov qword [rel ev_tmp + 4], rax     ; ev_tmp.data.fd = sfd at packed offset +4
    mov eax, SYS_EPOLL_CTL              ; RAX = 233 (__NR_epoll_ctl), zero-extended
    mov rdi, [rel epfd]                 ; Arg1 (RDI) = epoll fd
    mov esi, EPOLL_CTL_ADD              ; Arg2 (RSI) = 1 (add fd to interest list), zero-extended
    mov rdx, [rel sfd]                  ; Arg3 (RDX) = target socket fd
    lea r10, [rel ev_tmp]               ; Arg4 (R10) = &ev_tmp (syscall ABI uses R10 instead of RCX)
    syscall                             ; Ring-3 -> Ring-0 sys_epoll_ctl

    WRITE_FD STDOUT, msg_online, len_online ; Syscall write(1, msg_online, len_online)

.ev_loop:
    mov eax, SYS_EPOLL_WAIT             ; block in kernel until >= 1 fd is ready (timeout=-1)
    mov rdi, [rel epfd]                 ; Arg1 (RDI) = epoll fd
    lea rsi, [rel events]               ; Arg2 (RSI) = RIP-relative events[32] output array (384B)
    mov edx, MAX_EVENTS                 ; Arg3 (RDX) = 32 max events per wait call, zero-extended
    mov r10d, -1                        ; Arg4 (R10) = -1 (0x00000000FFFFFFFF; wait indefinitely)
    syscall                             ; Ring-3 -> Ring-0 sys_epoll_wait; returns ready count in RAX
    cmp eax, 0                          ; interrupted or 0 events -> retry
    jle .ev_loop                        ; Retry if EAX <= 0 (e.g. -EINTR from signal)

    mov r12d, eax                       ; r12 = ready event count
    lea r13, [rel events]               ; r13 = cursor into 12-byte epoll_event array

.next_ev:
    test r12d, r12d                     ; all ready events processed?
    jz .ev_loop                         ; If ZF=1 (0 remaining events), return to sys_epoll_wait
    mov r14, [r13 + 4]                  ; r14 = epoll_event.data.fd
    cmp r14, [rel sfd]                  ; is it the listening socket?
    jne .client_io                      ; If ZF=0 (client socket), read HTTP/WS payload

.accept_more:
    mov eax, SYS_ACCEPT4                ; drain all pending connections on non-blocking sfd
    mov rdi, [rel sfd]                  ; Arg1 (RDI) = listening socket fd
    xor esi, esi                        ; Arg2 (RSI) = NULL (peer sockaddr not needed)
    xor edx, edx                        ; Arg3 (RDX) = NULL (addrlen not needed)
    mov r10d, SOCK_NONBLOCK             ; accepted client fd inherits non-blocking mode
    syscall                             ; Ring-3 -> Ring-0 sys_accept4; returns client fd or -EAGAIN
    test eax, eax                       ; -EAGAIN (<0) -> no more pending clients
    js .adv_ev                          ; Branch if SF=1 (accept queue drained)
    mov dword [rel ev_tmp], EPOLLIN     ; Set ev_tmp.events = EPOLLIN for new client fd
    mov qword [rel ev_tmp + 4], rax     ; Set ev_tmp.data.fd = newly accepted client fd
    mov rdx, rax                        ; Arg3 (RDX) = client fd for sys_epoll_ctl
    mov eax, SYS_EPOLL_CTL              ; add client fd to epoll interest list
    mov rdi, [rel epfd]                 ; Arg1 (RDI) = epoll fd
    mov esi, EPOLL_CTL_ADD              ; Arg2 (RSI) = 1 (EPOLL_CTL_ADD), zero-extended
    lea r10, [rel ev_tmp]               ; Arg4 (R10) = &ev_tmp
    syscall                             ; Ring-3 -> Ring-0 sys_epoll_ctl(epfd, ADD, client_fd, &ev_tmp)
    jmp .accept_more                    ; Loop to drain any additional queued SYN-ACKed clients

.client_io:
    mov eax, SYS_READ                   ; RAX = 0 (__NR_read), zero-extended
    mov rdi, r14                        ; Arg1 (RDI) = ready client fd
    lea rsi, [rel req_buf]              ; Arg2 (RSI) = RIP-relative 2 KiB request/frame buffer
    mov edx, 2047                       ; Arg3 (RDX) = max read 2047 bytes, zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_read; returns bytes read, 0=EOF, <0=-errno
    cmp rax, 0                          ; Compare bytes read vs 0 (updates ZF/SF/OF)
    je .close_cli                       ; EOF (RAX == 0): client closed TCP connection
    jl .adv_ev                          ; EAGAIN

    ; Check if HTTP Upgrade ("GET ")
    cmp dword [rel req_buf], 0x20544547 ; "GET "
    je .do_handshake                    ; Branch if ZF=1 (HTTP WebSocket Upgrade request)

    ; Otherwise treat as RFC 6455 masked client frame (FIN=1, len<=125)
    cmp rax, 6                          ; Minimum masked frame = 2B header + 4B masking key
    jl .close_cli                       ; Truncated/invalid frame -> close client
    lea rsi, [rel req_buf]              ; RSI = base of received WebSocket frame
    movzx ecx, byte [rsi + 1]           ; Zero-extend frame byte 1 (MASK bit + 7-bit len) into ECX
    and ecx, 0x7F                       ; payload len

    ; Unmask with AVX2 vpbroadcastd + vpxor
    vpbroadcastd ymm15, [rsi + 2]       ; broadcast 4-byte masking key across 8 x 32b lanes
    lea r8, [rsi + 6]                   ; r8 = masked payload start
    lea rdi, [rel ws_out]               ; RDI = output frame buffer (RIP-relative)
    mov byte [rdi], 0x81                ; FIN + Text frame
    mov [rdi + 1], cl                   ; unmasked server->client len
    add rdi, 2                          ; Advance output pointer past 2-byte server WS header
    mov edx, ecx                        ; EDX = remaining payload byte count (zero-extended)
.unmask_lp:
    vmovdqu ymm0, [r8]                  ; load 32 masked bytes
    vpxor   ymm0, ymm0, ymm15           ; 32-byte parallel XOR unmask
    vmovdqu [rdi], ymm0                 ; store 32 unmasked bytes
    add r8, 32                          ; Advance masked source cursor by 32 bytes
    add rdi, 32                         ; Advance unmasked destination cursor by 32 bytes
    sub edx, 32                         ; remaining -= 32 (updates RFLAGS)
    jg .unmask_lp                       ; Continue 32-byte AVX2 chunks while EDX > 0
    vzeroupper                          ; clear upper YMM lanes before SYS_WRITE

    lea rdx, [rcx + 2]                  ; Arg3 (RDX) = 2B frame header + RCX payload bytes
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov rdi, r14                        ; Arg1 (RDI) = client socket fd (64-bit move)
    lea rsi, [rel ws_out]               ; Arg2 (RSI) = unmasked echo frame buffer
    syscall                             ; Ring-3 -> Ring-0 sys_write(client_fd, ws_out, rcx+2)
    jmp .adv_ev                         ; Advance to next ready epoll event

.do_handshake:
    ; Find "Sec-WebSocket-Key: " in req_buf
    lea rdi, [rel req_buf]              ; RDI = start of HTTP request buffer
    mov rcx, rax                        ; RCX = total request bytes read
    sub rcx, hdr_key_len                ; RCX = max search offset (len - 19); updates RFLAGS
    jle .close_cli                      ; Request too short to contain header -> close
    xor rbx, rbx                        ; RBX = outer scan offset (0..rcx-1)
.find_k:
    cmp rbx, rcx                        ; Reached end of searchable request buffer?
    jge .close_cli                      ; Header not found -> close client
    lea rsi, [rdi + rbx]                ; RSI = candidate substring &req_buf[rbx]
    push rcx                            ; Preserve outer limit RCX on stack (RSP -= 8)
    mov rcx, hdr_key_len                ; RCX = 19 ("Sec-WebSocket-Key: " length)
    lea r8, [rel hdr_key]               ; R8 = RIP-relative target header string
    xor r9, r9                          ; R9 = inner match byte index (0..18)
.cmp_hdr:
    mov al, [rsi + r9]                  ; Load candidate byte req_buf[rbx + r9] into AL
    cmp al, [r8 + r9]                   ; Compare vs hdr_key[r9]; updates RFLAGS
    jne .hdr_miss                       ; Mismatch (ZF=0): break inner loop
    inc r9                              ; Advance inner index R9 += 1
    cmp r9, rcx                         ; Matched all 19 bytes?
    jl .cmp_hdr                         ; Continue inner compare while R9 < 19
    pop rcx                             ; Restore stack balance (RSP += 8) before jumping out
    jmp .got_key                        ; Found header; RSI points to "Sec-WebSocket-Key: ..."
.hdr_miss:
    pop rcx                             ; Restore outer search limit RCX from stack
    inc rbx                             ; Advance outer scan offset RBX += 1
    jmp .find_k                         ; Retry at next byte offset

.got_key:
    ; Copy 24-char Sec-WebSocket-Key + 36-char GUID = 60 bytes into sha_in
    add rsi, hdr_key_len                ; Skip past "Sec-WebSocket-Key: " to start of Base64 key
    lea rdi, [rel sha_in]               ; RDI = RIP-relative SHA-1 input buffer (128B)
    xor ecx, ecx                        ; RCX = key byte counter (0..31)
.cp_k:
    mov al, [rsi + rcx]                 ; Load byte from client key header
    cmp al, 13                          ; Hit CR ('\r') end of header line?
    je .cp_guid                         ; Stop copying key if ZF=1
    cmp al, 10                          ; Hit LF ('\n')?
    je .cp_guid                         ; Stop copying key if ZF=1
    cmp ecx, 32                         ; Guard against malformed >32B key
    jge .cp_guid                        ; Cap key length if ECX >= 32
    mov [rdi + rcx], al                 ; Copy key byte into sha_in[rcx]
    inc ecx                             ; ECX += 1 (zero-extends RCX)
    jmp .cp_k                           ; Copy next key byte
.cp_guid:
    lea rsi, [rel ws_guid]              ; RSI = RIP-relative RFC 6455 magic GUID (36 bytes)
    add rdi, rcx                        ; RDI = &sha_in[key_len] (append position)
    push rcx                            ; Save key_len across rep movsb (which decrements RCX->0)
    mov ecx, ws_guid_len                ; RCX = 36 bytes (zero-extended)
    rep movsb                           ; Copy 36B GUID from [RSI++] to [RDI++], RCX--
    pop rcx                             ; Restore key_len into RCX
    add rcx, ws_guid_len                ; total input len (60 bytes)

    ; Compute SHA-1(sha_in, rcx) -> sha_digest[20]
    call sha1_hash                      ; Compute 160-bit SHA-1 digest into [sha_digest]

    ; Base64 encode 20 bytes -> 28 chars in accept_b64
    call b64_encode_20                  ; Encode 20B digest into 28 ASCII Base64 chars at [accept_b64]

    ; Build HTTP 101 response
    lea rdi, [rel resp_buf]             ; RDI = HTTP 101 response assembly buffer
    lea rsi, [rel http_101_pre]         ; RSI = static HTTP 101 headers prefix
    mov ecx, len_101_pre                ; RCX = prefix byte length (zero-extended)
    rep movsb                           ; Copy HTTP headers prefix into resp_buf
    lea rsi, [rel accept_b64]           ; RSI = 28-byte Base64 Sec-WebSocket-Accept token
    mov ecx, 28                         ; RCX = 28 bytes
    rep movsb                           ; Append Base64 token after "Sec-WebSocket-Accept: "
    mov dword [rdi], 0x0A0D0A0D         ; "\r\n\r\n"
    add rdi, 4                          ; Advance RDI past trailing 4-byte CRLFCRLF

    lea rsi, [rel resp_buf]             ; Arg2 (RSI) = start of assembled HTTP 101 response
    mov rdx, rdi                        ; RDX = end pointer
    sub rdx, rsi                        ; Arg3 (RDX) = total response byte length (end - start)
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov edi, r14d                       ; Arg1 (RDI) = client fd (32-bit move zero-extends)
    syscall                             ; Ring-3 -> Ring-0 sys_write(client_fd, resp_buf, rdx)
    jmp .adv_ev                         ; Move to next ready epoll event

.close_cli:
    mov eax, SYS_EPOLL_CTL              ; RAX = 233 (__NR_epoll_ctl), zero-extended
    mov rdi, [rel epfd]                 ; Arg1 (RDI) = epoll fd
    mov esi, EPOLL_CTL_DEL              ; Arg2 (RSI) = 2 (remove client fd from epoll)
    mov rdx, r14                        ; Arg3 (RDX) = client fd
    xor r10d, r10d                      ; Arg4 (R10) = NULL (ignored for EPOLL_CTL_DEL)
    syscall                             ; Ring-3 -> Ring-0 sys_epoll_ctl(epfd, DEL, client_fd, NULL)
    mov eax, SYS_CLOSE                  ; RAX = 3 (__NR_close), zero-extended
    mov rdi, r14                        ; Arg1 (RDI) = client fd
    syscall                             ; Ring-3 -> Ring-0 sys_close(client_fd)

.adv_ev:
    add r13, 12                         ; Advance epoll_event cursor by sizeof(epoll_event)=12B
    dec r12d                            ; Decrement remaining ready events count (updates ZF/SF)
    jmp .next_ev                        ; Process next ready event in events[]

.fatal:
    EXIT_CODE 1                         ; Syscall exit(1) on fatal socket/epoll setup failure

; ------------------------------------------------------------------------------
; sha1_hash(rcx = len <= 55..63? Wait: 60 bytes -> 2 blocks!)
; Handles up to 119 bytes cleanly (1 or 2 64-byte SHA-1 blocks)
; ------------------------------------------------------------------------------
sha1_hash:
    push rbx                            ; Save callee-saved RBX on stack (RSP -= 8)
    push rbp                            ; Save callee-saved RBP on stack (RSP -= 8)
    push r12                            ; Save callee-saved R12 on stack (RSP -= 8)
    push r13                            ; Save callee-saved R13 on stack (RSP -= 8)
    push r14                            ; Save callee-saved R14 on stack (RSP -= 8)
    push r15                            ; Save callee-saved R15 on stack (RSP -= 8)

    ; Pad sha_in[0..rcx-1] in place (sha_in is 128 bytes)
    lea rdi, [rel sha_in]               ; RDI = RIP-relative 128-byte SHA-1 padded block buffer
    mov byte [rdi + rcx], 0x80          ; Append FIPS 180-4 '1' bit marker (0x80) at sha_in[len]
    lea rax, [rcx + 1]                  ; RAX = current padded length (len + 1)
    mov rdx, 56                         ; Target offset for 64-bit big-endian bit-length in 1-block mode
    cmp rax, 56                         ; Does len+1 fit before last 8 bytes of block 0?
    jle .one_blk                        ; If <= 56, pad to 56 bytes (1 SHA-1 block)
    mov rdx, 120                        ; Otherwise pad to 120 bytes (2 SHA-1 blocks = 128B total)
.one_blk:
    cmp rax, rdx                        ; Reached 8-byte bit-length slot (56 or 120)?
    jge .put_len                        ; Exit zero-padding loop when RAX >= RDX
    mov byte [rdi + rax], 0             ; Append 0x00 padding byte
    inc rax                             ; RAX += 1
    jmp .one_blk                        ; Continue zero-padding
.put_len:
    mov rbx, rcx                        ; RBX = original message byte length
    shl rbx, 3                          ; RBX = message length in bits (bytes * 8)
    bswap rbx                           ; Convert 64-bit bit-length from little-endian to big-endian
    mov [rdi + rax], rbx                ; Write big-endian 64-bit length at byte 56 or 120
    add rax, 8                          ; Total padded byte length (64 or 128)
    shr rax, 6                          ; block count (1 or 2)
    mov rbp, rax                        ; RBP = remaining 64-byte SHA-1 blocks to compress

    ; H0..H4
    mov r8d,  0x67452301                ; H0 initial FIPS 180-4 chaining state (zero-extends R8)
    mov r9d,  0xEFCDAB89                ; H1 initial state (zero-extends R9)
    mov r10d, 0x98BADCFE                ; H2 initial state (zero-extends R10)
    mov r11d, 0x10325476                ; H3 initial state (zero-extends R11)
    mov r12d, 0xC3D2E1F0                ; H4 initial state (zero-extends R12)

    lea rsi, [rel sha_in]               ; RSI = pointer to current 64-byte input block
.sha_blk:
    test rbp, rbp                       ; Any blocks remaining? (sets ZF=1 when RBP == 0)
    jz .sha_done                        ; Exit compression loop when all blocks processed
    lea rdi, [rel sha_w]                ; RDI = 80-dword (320B) message schedule W[0..79]
    xor ecx, ecx                        ; ECX = word index t (0..15)
.w0_15:
    mov eax, [rsi + rcx*4]              ; Load 32-bit word from block[t*4] (little-endian)
    bswap eax                           ; Byte-swap to big-endian 32-bit SHA-1 word
    mov [rdi + rcx*4], eax              ; Store W[t] in message schedule
    inc ecx                             ; t += 1 (zero-extends RCX)
    cmp ecx, 16                         ; Loaded first 16 words?
    jl .w0_15                           ; Loop for t = 0..15
.w16_79:
    mov eax, [rdi + rcx*4 - 12]         ; EAX = W[t - 3]
    xor eax, [rdi + rcx*4 - 32]         ; EAX ^= W[t - 8]
    xor eax, [rdi + rcx*4 - 56]         ; EAX ^= W[t - 14]
    xor eax, [rdi + rcx*4 - 64]         ; EAX ^= W[t - 16]
    rol eax, 1                          ; SHA-1 schedule rotation: ROTL^1(W[t-3]^W[t-8]^W[t-14]^W[t-16])
    mov [rdi + rcx*4], eax              ; Store expanded word W[t]
    inc ecx                             ; t += 1
    cmp ecx, 80                         ; Expanded all 80 schedule words?
    jl .w16_79                          ; Loop for t = 16..79

    push rsi                            ; Save block pointer on stack across 80 rounds
    push rbp                            ; Save remaining block count on stack
    push r8                             ; Save H0 before working vars a..e mutate
    push r9                             ; Save H1
    push r10                            ; Save H2
    push r11                            ; Save H3
    push r12                            ; Save H4

    ; a=r8d, b=r9d, c=r10d, d=r11d, e=r12d
    xor ecx, ecx                        ; ECX = round index t (0..79)
.rnd:
    cmp ecx, 20                         ; Rounds 0..19?
    jl .f0                              ; Use Ch(b,c,d) and K0
    cmp ecx, 40                         ; Rounds 20..39?
    jl .f1                              ; Use Parity(b,c,d) and K1
    cmp ecx, 60                         ; Rounds 40..59?
    jl .f2                              ; Use Maj(b,c,d) and K2
    ; f3: b ^ c ^ d, k = 0xCA62C1D6
    mov eax, r9d                        ; EAX = b
    xor eax, r10d                       ; EAX = b ^ c
    xor eax, r11d                       ; EAX = b ^ c ^ d (Parity)
    mov edx, 0xCA62C1D6                 ; EDX = K3 round constant (rounds 60..79)
    jmp .mix                            ; Jump to state mixing step
.f0:
    mov eax, r9d                        ; EAX = b
    and eax, r10d                       ; EAX = b & c
    mov ebx, r9d                        ; EBX = b
    not ebx                             ; EBX = ~b (bitwise NOT; does not affect RFLAGS)
    and ebx, r11d                       ; EBX = (~b) & d
    or  eax, ebx                        ; EAX = Ch(b,c,d) = (b & c) | ((~b) & d)
    mov edx, 0x5A827999                 ; EDX = K0 round constant (rounds 0..19)
    jmp .mix                            ; Jump to state mixing step
.f1:
    mov eax, r9d                        ; EAX = b
    xor eax, r10d                       ; EAX = b ^ c
    xor eax, r11d                       ; EAX = Parity(b,c,d) = b ^ c ^ d
    mov edx, 0x6ED9EBA1                 ; EDX = K1 round constant (rounds 20..39)
    jmp .mix                            ; Jump to state mixing step
.f2:
    mov eax, r9d                        ; EAX = b
    and eax, r10d                       ; EAX = b & c
    mov ebx, r9d                        ; EBX = b
    and ebx, r11d                       ; EBX = b & d
    or  eax, ebx                        ; EAX = (b & c) | (b & d)
    mov ebx, r10d                       ; EBX = c
    and ebx, r11d                       ; EBX = c & d
    or  eax, ebx                        ; EAX = Maj(b,c,d) = (b&c)|(b&d)|(c&d)
    mov edx, 0x8F1BBCDC                 ; EDX = K2 round constant (rounds 40..59)
.mix:
    mov ebx, r8d                        ; EBX = a
    rol ebx, 5                          ; EBX = ROTL^5(a); updates CF/OF
    add eax, ebx                        ; EAX = f(b,c,d) + ROTL^5(a) (mod 2^32)
    add eax, r12d                       ; EAX += e (mod 2^32)
    add eax, edx                        ; EAX += K_t (mod 2^32)
    add eax, [rdi + rcx*4]              ; EAX += W[t] -> TEMP (mod 2^32)

    mov r12d, r11d                      ; e = d
    mov r11d, r10d                      ; d = c
    rol r9d, 30                         ; b = ROTL^30(b)
    mov r10d, r9d                       ; c = old ROTL^30(b)
    mov r9d, r8d                        ; b = old a
    mov r8d, eax                        ; a = TEMP

    inc ecx                             ; t += 1
    cmp ecx, 80                         ; Completed 80 compression rounds?
    jl .rnd                             ; Continue next round while t < 80

    pop rax                             ; Pop saved H4
    add r12d, eax                       ; H4 += e (mod 2^32)
    pop rax                             ; Pop saved H3
    add r11d, eax                       ; H3 += d (mod 2^32)
    pop rax                             ; Pop saved H2
    add r10d, eax                       ; H2 += c (mod 2^32)
    pop rax                             ; Pop saved H1
    add r9d, eax                        ; H1 += b (mod 2^32)
    pop rax                             ; Pop saved H0
    add r8d, eax                        ; H0 += a (mod 2^32)
    pop rbp                             ; Restore remaining block count
    pop rsi                             ; Restore current block pointer

    add rsi, 64                         ; Advance input pointer to next 64-byte SHA-1 block
    dec rbp                             ; Decrement remaining block count (updates ZF)
    jmp .sha_blk                        ; Loop for next block

.sha_done:
    lea rdi, [rel sha_digest]           ; RDI = RIP-relative 20-byte digest output buffer
    bswap r8d                           ; Convert H0 to big-endian byte order
    bswap r9d                           ; Convert H1 to big-endian byte order
    bswap r10d                          ; Convert H2 to big-endian byte order
    bswap r11d                          ; Convert H3 to big-endian byte order
    bswap r12d                          ; Convert H4 to big-endian byte order
    mov [rdi + 0],  r8d                 ; Store digest bytes [0..3]
    mov [rdi + 4],  r9d                 ; Store digest bytes [4..7]
    mov [rdi + 8],  r10d                ; Store digest bytes [8..11]
    mov [rdi + 12], r11d                ; Store digest bytes [12..15]
    mov [rdi + 16], r12d                ; Store digest bytes [16..19]

    pop r15                             ; Restore callee-saved R15
    pop r14                             ; Restore callee-saved R14
    pop r13                             ; Restore callee-saved R13
    pop r12                             ; Restore callee-saved R12
    pop rbp                             ; Restore callee-saved RBP
    pop rbx                             ; Restore callee-saved RBX
    ret                                 ; Pop return RIP and resume caller

; Base64-encode 20 bytes from sha_digest -> 28 bytes in accept_b64
b64_encode_20:
    lea rsi, [rel sha_digest]           ; RSI = 20-byte SHA-1 binary digest input
    lea rdi, [rel accept_b64]           ; RDI = 28-byte Base64 ASCII output buffer
    lea rbx, [rel b64_tbl]              ; RBX = 64-byte Base64 lookup alphabet table
    mov ecx, 6                          ; 6 x 3 = 18 bytes -> 24 chars
.b64_lp:
    movzx eax, byte [rsi]               ; Zero-extend byte[0] into EAX
    movzx edx, byte [rsi + 1]           ; Zero-extend byte[1] into EDX
    movzx r8d, byte [rsi + 2]           ; Zero-extend byte[2] into R8D
    shl eax, 16                         ; Place byte[0] in bits [23:16]
    shl edx, 8                          ; Place byte[1] in bits [15:8]
    or  eax, edx                        ; Merge byte[1] into 24-bit triplet
    or  eax, r8d                        ; EAX = 24-bit big-endian packed triplet (byte0<<16|byte1<<8|byte2)

    mov edx, eax                        ; Copy 24-bit triplet to EDX
    shr edx, 18                         ; Extract top 6-bit sextet [23:18]
    and edx, 0x3F                       ; Mask to 0..63 index
    mov dl, [rbx + rdx]                 ; Table lookup b64_tbl[sextet0] -> DL
    mov [rdi], dl                       ; Write Base64 char 0

    mov edx, eax                        ; Copy 24-bit triplet to EDX
    shr edx, 12                         ; Extract sextet 1 [17:12]
    and edx, 0x3F                       ; Mask to 0..63 index
    mov dl, [rbx + rdx]                 ; Table lookup b64_tbl[sextet1] -> DL
    mov [rdi + 1], dl                   ; Write Base64 char 1

    mov edx, eax                        ; Copy 24-bit triplet to EDX
    shr edx, 6                          ; Extract sextet 2 [11:6]
    and edx, 0x3F                       ; Mask to 0..63 index
    mov dl, [rbx + rdx]                 ; Table lookup b64_tbl[sextet2] -> DL
    mov [rdi + 2], dl                   ; Write Base64 char 2

    and eax, 0x3F                       ; Extract bottom sextet 3 [5:0] in EAX
    mov al, [rbx + rax]                 ; Table lookup b64_tbl[sextet3] -> AL
    mov [rdi + 3], al                   ; Write Base64 char 3

    add rsi, 3                          ; Advance input pointer by 3 raw bytes
    add rdi, 4                          ; Advance output pointer by 4 Base64 chars
    dec ecx                             ; Decrement triplet counter (sets ZF=1 after 6 iterations)
    jnz .b64_lp                         ; Repeat for next 3-byte group

    ; Final 2 bytes (18, 19) -> 3 chars + '='
    movzx eax, byte [rsi]               ; Zero-extend byte[18] into EAX
    movzx edx, byte [rsi + 1]           ; Zero-extend byte[19] into EDX
    shl eax, 16                         ; Shift byte[18] into bits [23:16]
    shl edx, 8                          ; Shift byte[19] into bits [15:8] (bits [7:0] = 0 padding)
    or  eax, edx                        ; EAX = 16-bit tail shifted to 24-bit frame
    mov edx, eax                        ; Copy to EDX
    shr edx, 18                         ; Extract sextet 0 [23:18]
    and edx, 0x3F                       ; Mask 6 bits (0..63)
    mov dl, [rbx + rdx]                 ; Lookup Base64 char in b64_tbl
    mov [rdi], dl                       ; Store char 24
    mov edx, eax                        ; Copy to EDX
    shr edx, 12                         ; Extract sextet 1 [17:12]
    and edx, 0x3F                       ; Mask 6 bits
    mov dl, [rbx + rdx]                 ; Lookup Base64 char in b64_tbl
    mov [rdi + 1], dl                   ; Store char 25
    mov edx, eax                        ; Copy to EDX
    shr edx, 6                          ; Extract sextet 2 [11:6] (bottom 2 bits are zero-padded)
    and edx, 0x3F                       ; Mask 6 bits
    mov dl, [rbx + rdx]                 ; Lookup Base64 char in b64_tbl
    mov [rdi + 2], dl                   ; Store char 26
    mov byte [rdi + 3], '='             ; Append RFC 4648 '=' padding char at index 27
    ret                                 ; Return to caller (accept_b64[0..27] ready)
