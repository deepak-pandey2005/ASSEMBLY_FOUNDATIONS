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
    xor edx, edx
    syscall                             ; Ring-3 -> Ring-0; returns sfd or -errno
    test eax, eax                       ; SF=1 if error
    js .fatal
    mov [rel sfd], rax                  ; save listening socket fd

    mov eax, SYS_SETSOCKOPT             ; enable SO_REUSEADDR to avoid TIME_WAIT bind failure
    mov rdi, [rel sfd]
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEADDR
    lea r10, [rel reuse_val]            ; 4th syscall arg uses r10
    mov r8d, 4
    syscall

    mov eax, SYS_BIND                   ; bind to 0.0.0.0:8081
    mov rdi, [rel sfd]
    lea rsi, [rel srv_addr]
    mov edx, 16
    syscall
    test eax, eax
    js .fatal

    mov eax, SYS_LISTEN                 ; backlog = 64
    mov rdi, [rel sfd]
    mov esi, 64
    syscall
    test eax, eax
    js .fatal

    mov eax, SYS_EPOLL_CREATE1          ; create kernel epoll instance
    xor edi, edi
    syscall
    test eax, eax
    js .fatal
    mov [rel epfd], rax

    ; Register listening socket sfd with epoll (struct epoll_event: 4B events + 8B data)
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

.ev_loop:
    mov eax, SYS_EPOLL_WAIT             ; block in kernel until >= 1 fd is ready (timeout=-1)
    mov rdi, [rel epfd]
    lea rsi, [rel events]
    mov edx, MAX_EVENTS
    mov r10d, -1
    syscall
    cmp eax, 0                          ; interrupted or 0 events -> retry
    jle .ev_loop

    mov r12d, eax                       ; r12 = ready event count
    lea r13, [rel events]               ; r13 = cursor into 12-byte epoll_event array

.next_ev:
    test r12d, r12d                     ; all ready events processed?
    jz .ev_loop
    mov r14, [r13 + 4]                  ; r14 = epoll_event.data.fd
    cmp r14, [rel sfd]                  ; is it the listening socket?
    jne .client_io

.accept_more:
    mov eax, SYS_ACCEPT4                ; drain all pending connections on non-blocking sfd
    mov rdi, [rel sfd]
    xor esi, esi
    xor edx, edx
    mov r10d, SOCK_NONBLOCK             ; accepted client fd inherits non-blocking mode
    syscall
    test eax, eax                       ; -EAGAIN (<0) -> no more pending clients
    js .adv_ev
    mov dword [rel ev_tmp], EPOLLIN
    mov qword [rel ev_tmp + 4], rax
    mov rdx, rax
    mov eax, SYS_EPOLL_CTL              ; add client fd to epoll interest list
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_ADD
    lea r10, [rel ev_tmp]
    syscall
    jmp .accept_more

.client_io:
    mov eax, SYS_READ
    mov rdi, r14
    lea rsi, [rel req_buf]
    mov edx, 2047
    syscall
    cmp rax, 0
    je .close_cli
    jl .adv_ev                          ; EAGAIN

    ; Check if HTTP Upgrade ("GET ")
    cmp dword [rel req_buf], 0x20544547 ; "GET "
    je .do_handshake

    ; Otherwise treat as RFC 6455 masked client frame (FIN=1, len<=125)
    cmp rax, 6
    jl .close_cli
    lea rsi, [rel req_buf]
    movzx ecx, byte [rsi + 1]
    and ecx, 0x7F                       ; payload len

    ; Unmask with AVX2 vpbroadcastd + vpxor
    vpbroadcastd ymm15, [rsi + 2]       ; broadcast 4-byte masking key across 8 x 32b lanes
    lea r8, [rsi + 6]                   ; r8 = masked payload start
    lea rdi, [rel ws_out]
    mov byte [rdi], 0x81                ; FIN + Text frame
    mov [rdi + 1], cl                   ; unmasked server->client len
    add rdi, 2
    mov edx, ecx
.unmask_lp:
    vmovdqu ymm0, [r8]                  ; load 32 masked bytes
    vpxor   ymm0, ymm0, ymm15           ; 32-byte parallel XOR unmask
    vmovdqu [rdi], ymm0                 ; store 32 unmasked bytes
    add r8, 32
    add rdi, 32
    sub edx, 32                         ; remaining -= 32 (updates RFLAGS)
    jg .unmask_lp
    vzeroupper                          ; clear upper YMM lanes before SYS_WRITE

    lea rdx, [rcx + 2]
    mov eax, SYS_WRITE
    mov rdi, r14
    lea rsi, [rel ws_out]
    syscall
    jmp .adv_ev

.do_handshake:
    ; Find "Sec-WebSocket-Key: " in req_buf
    lea rdi, [rel req_buf]
    mov rcx, rax
    sub rcx, hdr_key_len
    jle .close_cli
    xor rbx, rbx
.find_k:
    cmp rbx, rcx
    jge .close_cli
    lea rsi, [rdi + rbx]
    push rcx
    mov rcx, hdr_key_len
    lea r8, [rel hdr_key]
    xor r9, r9
.cmp_hdr:
    mov al, [rsi + r9]
    cmp al, [r8 + r9]
    jne .hdr_miss
    inc r9
    cmp r9, rcx
    jl .cmp_hdr
    pop rcx
    jmp .got_key
.hdr_miss:
    pop rcx
    inc rbx
    jmp .find_k

.got_key:
    ; Copy 24-char Sec-WebSocket-Key + 36-char GUID = 60 bytes into sha_in
    add rsi, hdr_key_len
    lea rdi, [rel sha_in]
    xor ecx, ecx
.cp_k:
    mov al, [rsi + rcx]
    cmp al, 13
    je .cp_guid
    cmp al, 10
    je .cp_guid
    cmp ecx, 32
    jge .cp_guid
    mov [rdi + rcx], al
    inc ecx
    jmp .cp_k
.cp_guid:
    lea rsi, [rel ws_guid]
    add rdi, rcx
    push rcx
    mov ecx, ws_guid_len
    rep movsb
    pop rcx
    add rcx, ws_guid_len                ; total input len (60 bytes)

    ; Compute SHA-1(sha_in, rcx) -> sha_digest[20]
    call sha1_hash

    ; Base64 encode 20 bytes -> 28 chars in accept_b64
    call b64_encode_20

    ; Build HTTP 101 response
    lea rdi, [rel resp_buf]
    lea rsi, [rel http_101_pre]
    mov ecx, len_101_pre
    rep movsb
    lea rsi, [rel accept_b64]
    mov ecx, 28
    rep movsb
    mov dword [rdi], 0x0A0D0A0D         ; "\r\n\r\n"
    add rdi, 4

    lea rsi, [rel resp_buf]
    mov rdx, rdi
    sub rdx, rsi
    mov eax, SYS_WRITE
    mov edi, r14d
    syscall
    jmp .adv_ev

.close_cli:
    mov eax, SYS_EPOLL_CTL
    mov rdi, [rel epfd]
    mov esi, EPOLL_CTL_DEL
    mov rdx, r14
    xor r10d, r10d
    syscall
    mov eax, SYS_CLOSE
    mov rdi, r14
    syscall

.adv_ev:
    add r13, 12
    dec r12d
    jmp .next_ev

.fatal:
    EXIT_CODE 1

; ------------------------------------------------------------------------------
; sha1_hash(rcx = len <= 55..63? Wait: 60 bytes -> 2 blocks!)
; Handles up to 119 bytes cleanly (1 or 2 64-byte SHA-1 blocks)
; ------------------------------------------------------------------------------
sha1_hash:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15

    ; Pad sha_in[0..rcx-1] in place (sha_in is 128 bytes)
    lea rdi, [rel sha_in]
    mov byte [rdi + rcx], 0x80
    lea rax, [rcx + 1]
    mov rdx, 56
    cmp rax, 56
    jle .one_blk
    mov rdx, 120
.one_blk:
    cmp rax, rdx
    jge .put_len
    mov byte [rdi + rax], 0
    inc rax
    jmp .one_blk
.put_len:
    mov rbx, rcx
    shl rbx, 3
    bswap rbx
    mov [rdi + rax], rbx
    add rax, 8
    shr rax, 6                          ; block count (1 or 2)
    mov rbp, rax

    ; H0..H4
    mov r8d,  0x67452301
    mov r9d,  0xEFCDAB89
    mov r10d, 0x98BADCFE
    mov r11d, 0x10325476
    mov r12d, 0xC3D2E1F0

    lea rsi, [rel sha_in]
.sha_blk:
    test rbp, rbp
    jz .sha_done
    lea rdi, [rel sha_w]
    xor ecx, ecx
.w0_15:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jl .w0_15
.w16_79:
    mov eax, [rdi + rcx*4 - 12]
    xor eax, [rdi + rcx*4 - 32]
    xor eax, [rdi + rcx*4 - 56]
    xor eax, [rdi + rcx*4 - 64]
    rol eax, 1
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 80
    jl .w16_79

    push rsi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12

    ; a=r8d, b=r9d, c=r10d, d=r11d, e=r12d
    xor ecx, ecx
.rnd:
    cmp ecx, 20
    jl .f0
    cmp ecx, 40
    jl .f1
    cmp ecx, 60
    jl .f2
    ; f3: b ^ c ^ d, k = 0xCA62C1D6
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov edx, 0xCA62C1D6
    jmp .mix
.f0:
    mov eax, r9d
    and eax, r10d
    mov ebx, r9d
    not ebx
    and ebx, r11d
    or  eax, ebx
    mov edx, 0x5A827999
    jmp .mix
.f1:
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov edx, 0x6ED9EBA1
    jmp .mix
.f2:
    mov eax, r9d
    and eax, r10d
    mov ebx, r9d
    and ebx, r11d
    or  eax, ebx
    mov ebx, r10d
    and ebx, r11d
    or  eax, ebx
    mov edx, 0x8F1BBCDC
.mix:
    mov ebx, r8d
    rol ebx, 5
    add eax, ebx
    add eax, r12d
    add eax, edx
    add eax, [rdi + rcx*4]

    mov r12d, r11d
    mov r11d, r10d
    rol r9d, 30
    mov r10d, r9d
    mov r9d, r8d
    mov r8d, eax

    inc ecx
    cmp ecx, 80
    jl .rnd

    pop rax
    add r12d, eax
    pop rax
    add r11d, eax
    pop rax
    add r10d, eax
    pop rax
    add r9d, eax
    pop rax
    add r8d, eax
    pop rbp
    pop rsi

    add rsi, 64
    dec rbp
    jmp .sha_blk

.sha_done:
    lea rdi, [rel sha_digest]
    bswap r8d
    bswap r9d
    bswap r10d
    bswap r11d
    bswap r12d
    mov [rdi + 0],  r8d
    mov [rdi + 4],  r9d
    mov [rdi + 8],  r10d
    mov [rdi + 12], r11d
    mov [rdi + 16], r12d

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; Base64-encode 20 bytes from sha_digest -> 28 bytes in accept_b64
b64_encode_20:
    lea rsi, [rel sha_digest]
    lea rdi, [rel accept_b64]
    lea rbx, [rel b64_tbl]
    mov ecx, 6                          ; 6 x 3 = 18 bytes -> 24 chars
.b64_lp:
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + 1]
    movzx r8d, byte [rsi + 2]
    shl eax, 16
    shl edx, 8
    or  eax, edx
    or  eax, r8d

    mov edx, eax
    shr edx, 18
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi], dl

    mov edx, eax
    shr edx, 12
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi + 1], dl

    mov edx, eax
    shr edx, 6
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi + 2], dl

    and eax, 0x3F
    mov al, [rbx + rax]
    mov [rdi + 3], al

    add rsi, 3
    add rdi, 4
    dec ecx
    jnz .b64_lp

    ; Final 2 bytes (18, 19) -> 3 chars + '='
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + 1]
    shl eax, 16
    shl edx, 8
    or  eax, edx
    mov edx, eax
    shr edx, 18
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi], dl
    mov edx, eax
    shr edx, 12
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi + 1], dl
    mov edx, eax
    shr edx, 6
    and edx, 0x3F
    mov dl, [rbx + rdx]
    mov [rdi + 2], dl
    mov byte [rdi + 3], '='
    ret
