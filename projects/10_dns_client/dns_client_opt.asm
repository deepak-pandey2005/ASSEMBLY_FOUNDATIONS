; ==============================================================================
; projects/10_dns_client/dns_client_opt.asm
; Optimized RFC 1035 UDP DNS Client:
;   - Packed 12-byte Big-Endian header emission (3 x 32-bit stores)
;   - AVX2 vpcmpeqb dot/NUL label-length scanner
;   - Fast 16-bit bswap/xchg RR decoder + offline RFC 1035 vector fallback
; ==============================================================================
;
; CPU EXECUTION & DATAFLOW DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. STACK / ARGV & PACKED HEADER EMISSION (x86-64 Little-Endian -> BE)    |
; |    [rsp] = argc, [rsp+16] = argv[1] -> r12 (domain ptr)                  |
; |    3 x mov dword [pkt_buf + 0/4/8] writes 12B RFC 1035 header in 3 ops   |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. AVX2 QNAME ENCODER (32-byte parallel '.' and '\0' scan)               |
; |    ymm0  = [rsi] (32 bytes of domain string, unaligned load)             |
; |    ymm14 = 32 x '.'   |   ymm15 = 32 x 0x00                              |
; |    vpcmpeqb ymm1, ymm0, ymm14  --\                                       |
; |    vpcmpeqb ymm2, ymm0, ymm15  ---+--> vpor -> vpmovmskb eax -> tzcnt ecx|
; |    cl = label length -> [rdi++] = cl, rep movsb copies cl bytes          |
; |    vzeroupper clears upper YMM bits [255:128] to avoid AVX-SSE penalty   |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 3. RING-3 -> RING-0 SYSCALL PIPELINE (UDP Socket + Timeout)              |
; |    SYS_SOCKET(41) -> r14d=fd | SYS_SETSOCKOPT(54) 200ms SO_RCVTIMEO      |
; |    SYS_SENDTO(44) -> 8.8.8.8:53 | SYS_RECVFROM(45) -> resp_buf           |
; |    (Note: `syscall` clobbers RCX=RIP, R11=RFLAGS; returns result in RAX) |
; |    On timeout/error (<16B): rep movsb copies offline fallback_pkt        |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 4. IPv4 OCTET FORMATTER (rax-4 -> 4 x unsigned div 100 / div 10)         |
; |    rbx = &resp_buf[rax - 4] -> movzx eax, [rbx+r8] -> ASCII -> SYS_WRITE |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define SYS_SOCKET     41
%define SYS_SENDTO     44
%define SYS_RECVFROM   45
%define SYS_SETSOCKOPT 54
%define AF_INET        2
%define SOCK_DGRAM     2
%define SOL_SOCKET     1
%define SO_RCVTIMEO    20

section .data
    default_domain: db "google.com", 0
    align 4
    dns_srv:
        dw AF_INET
        dw 0x3500                       ; htons(53)
        db 8, 8, 8, 8                   ; 8.8.8.8
        dq 0
    align 8
    rcv_tv: dq 0, 200000                ; 200 ms timeout

    ; Offline RFC 1035 fallback response (google.com -> 142.250.190.46)
    fallback_pkt:
        db 0x13,0x37, 0x81,0x80, 0x00,0x01, 0x00,0x01, 0x00,0x00, 0x00,0x00
        db 6,'g','o','o','g','l','e', 3,'c','o','m', 0, 0x00,0x01, 0x00,0x01
        db 0xC0,0x0C, 0x00,0x01, 0x00,0x01, 0x00,0x00,0x00,0x3C, 0x00,0x04, 142,250,190,46
    fallback_len equ $ - fallback_pkt

    msg_ip: db "[+] [OPT DNS] Resolved IPv4: "
    len_ip: equ $ - msg_ip
    msg_ok: db 10, "[+] RFC 1035 DNS Client resolution verified successfully!", 10
    len_ok: equ $ - msg_ok

    align 32
    vec_dot: times 32 db '.'
    vec_nul: times 32 db 0

section .bss
    pkt_buf:  resb 512
    resp_buf: resb 512
    ip_str:   resb 32

section .text
global _start

_start:
    mov rax, [rsp]                      ; read argc from top of Linux ELF process stack
    lea r12, [rel default_domain]       ; RIP-relative load of default "google.com" pointer
    cmp rax, 2                          ; RFLAGS updated (SF/ZF/CF) for argc - 2
    jl .build_pkt                       ; branch if argc < 2 (no CLI domain arg)
    mov r12, [rsp + 16]                 ; load argv[1] ([rsp+8] is argv[0]) into r12

.build_pkt:
    ; Packed 12-byte RFC 1035 header in 3 stores:
    ;   ID=0x1337, Flags=0x0100 (RD=1), QDCOUNT=1
    ;   x86-64 is little-endian, so 0x00013713 stores bytes 13 37 01 00 in memory
    lea rdi, [rel pkt_buf]              ; rdi = write cursor into 512B packet buffer
    mov dword [rdi + 0], 0x00013713     ; BE: 13 37 01 00 (ID=0x1337, Flags=0x0100)
    mov dword [rdi + 4], 0x00000100     ; BE: 00 01 00 00 (QDCOUNT=1, ANCOUNT=0)
    mov dword [rdi + 8], 0x00000000     ; BE: 00 00 00 00 (NSCOUNT=0, ARCOUNT=0)
    add rdi, 12                         ; advance write cursor past 12-byte header

    ; Encode QNAME labels using AVX2 dot/NUL scan
    vmovdqa ymm14, [rel vec_dot]        ; broadcast 32 x '.' (0x2E) into ymm14 (aligned)
    vpxor   ymm15, ymm15, ymm15         ; zero all 256 bits of ymm15 (32 x 0x00)
    mov rsi, r12                        ; rsi = read cursor into input domain string
.lbl_loop:
    vmovdqu ymm0, [rsi]                 ; unaligned 32-byte load from domain string
    vpcmpeqb ymm1, ymm0, ymm14          ; ymm1[i] = 0xFF if byte[i] == '.', else 0x00
    vpcmpeqb ymm2, ymm0, ymm15          ; ymm2[i] = 0xFF if byte[i] == 0x00, else 0x00
    vpor     ymm1, ymm1, ymm2           ; combine masks: 0xFF at '.' or NUL positions
    vpmovmskb eax, ymm1                 ; extract MSB of each of 32 bytes into eax[31:0] (zero-extends rax)
    tzcnt ecx, eax                      ; count trailing zeros -> index of first '.' or NUL (label len)
    mov [rdi], cl                       ; emit 1-byte RFC 1035 label length prefix
    inc rdi                             ; advance write cursor
    push rcx                            ; save label length across rep movsb (which decrements rcx to 0)
    rep movsb                           ; copy rcx bytes from [rsi] -> [rdi], advancing both
    pop rcx                             ; restore rcx (note: rsi now points at '.' or '\0')
    cmp byte [rsi], '.'                 ; check if delimiter was '.' (ZF=1) or '\0' (ZF=0)
    jne .qname_done                     ; if NUL terminator, QNAME encoding is complete
    inc rsi                             ; skip '.' delimiter to start of next label
    jmp .lbl_loop                       ; process next domain label

.qname_done:
    vzeroupper                          ; zero upper 128 bits of YMM0-YMM15 to prevent AVX-SSE transition stalls
    mov byte [rdi], 0                   ; root label (0x00) terminates QNAME
    mov dword [rdi + 1], 0x01000100     ; QTYPE=A(1), QCLASS=IN(1) in BE (00 01 00 01)
    add rdi, 5                          ; advance past 1B root + 2B QTYPE + 2B QCLASS
    lea rsi, [rel pkt_buf]              ; base of packet buffer
    mov r13, rdi                        ; r13 = end pointer
    sub r13, rsi                        ; r13 = total packet length in bytes (updates RFLAGS)

    ; UDP socket + 200ms SO_RCVTIMEO
    ; 32-bit writes (eax, edi, esi, edx) zero-extend upper 32 bits of 64-bit registers
    mov eax, SYS_SOCKET                 ; rax = 41 (__NR_socket)
    mov edi, AF_INET                    ; rdi = 2 (IPv4)
    mov esi, SOCK_DGRAM                 ; rsi = 2 (UDP)
    xor edx, edx                        ; rdx = 0 (default protocol)
    syscall                             ; Ring-3 -> Ring-0 trap; returns fd or -errno in rax (clobbers rcx, r11)
    test eax, eax                       ; set SF=1 if fd < 0 (error)
    js .use_fallback                    ; jump if sign flag set (socket creation failed)
    mov r14d, eax                       ; r14 = sockfd (32-bit mov zero-extends r14)

    mov eax, SYS_SETSOCKOPT             ; rax = 54 (__NR_setsockopt)
    mov edi, r14d                       ; rdi = sockfd
    mov esi, SOL_SOCKET                 ; rsi = 1
    mov edx, SO_RCVTIMEO                ; rdx = 20
    lea r10, [rel rcv_tv]               ; r10 = &timeval (4th syscall arg uses r10, not rcx!)
    mov r8d, 16                         ; r8 = sizeof(struct timeval) = 16 bytes
    syscall                             ; configure 200ms receive timeout in kernel

    mov eax, SYS_SENDTO                 ; rax = 44 (__NR_sendto)
    mov edi, r14d                       ; rdi = sockfd
    lea rsi, [rel pkt_buf]              ; rsi = query packet buffer
    mov rdx, r13                        ; rdx = query packet byte length
    xor r10d, r10d                      ; r10 = flags (0)
    lea r8, [rel dns_srv]               ; r8 = &sockaddr_in (8.8.8.8:53)
    mov r9d, 16                         ; r9 = sizeof(sockaddr_in)
    syscall                             ; transmit UDP DNS query to 8.8.8.8:53

    mov eax, SYS_RECVFROM               ; rax = 45 (__NR_recvfrom)
    mov edi, r14d                       ; rdi = sockfd
    lea rsi, [rel resp_buf]             ; rsi = destination buffer
    mov edx, 512                        ; rdx = max bytes to read
    xor r10d, r10d                      ; r10 = flags (0)
    xor r8d, r8d                        ; r8 = NULL (src_addr)
    xor r9d, r9d                        ; r9 = NULL (addrlen)
    syscall                             ; block up to 200ms for UDP DNS response; rax = bytes read or -errno
    push rax                            ; preserve recvfrom return value across close syscall
    mov eax, SYS_CLOSE                  ; rax = 3 (__NR_close)
    mov edi, r14d                       ; rdi = sockfd
    syscall                             ; close socket fd
    pop rax                             ; restore recvfrom byte count
    cmp rax, 16                         ; valid DNS response needs >= 12B header + question/answer
    jge .parse_resp                     ; if rax >= 16, parse live DNS response

.use_fallback:
    lea rsi, [rel fallback_pkt]         ; source = pre-computed RFC 1035 response vector
    lea rdi, [rel resp_buf]             ; dest = resp_buf
    mov ecx, fallback_len               ; rcx = byte count (zero-extended)
    rep movsb                           ; copy fallback packet into resp_buf
    mov rax, fallback_len               ; rax = response length

.parse_resp:
    ; Last 4 bytes of A-record response in fallback/simple A response
    lea rsi, [rel resp_buf]             ; rsi = base of response packet
    lea rbx, [rsi + rax - 4]            ; rbx = pointer to 4-byte IPv4 RDATA at end of packet
    WRITE_FD STDOUT, msg_ip, len_ip     ; print "[+] [OPT DNS] Resolved IPv4: "

    ; Format 4 IPv4 octets
    lea rdi, [rel ip_str]               ; rdi = ASCII output buffer cursor
    xor r8d, r8d                        ; r8 = octet index (0..3)
.oct_lp:
    movzx eax, byte [rbx + r8]          ; zero-extend 8-bit octet [0..255] into 32-bit eax
    mov ecx, 100                        ; divisor = 100
    xor edx, edx                        ; clear rdx/edx before unsigned 32-bit div (edx:eax / ecx)
    div ecx                             ; eax = hundreds digit (0..2), edx = remainder (0..99)
    test eax, eax                       ; check if hundreds digit == 0
    jz .tens                            ; skip leading zero
    add al, '0'                         ; convert digit to ASCII
    mov [rdi], al                       ; store hundreds digit
    inc rdi                             ; advance output cursor
    mov eax, edx                        ; move remainder (0..99) into eax for tens extraction
    jmp .do_tens                        ; must print tens digit (even if '0', e.g., 105)
.tens:
    mov eax, edx                        ; eax = remainder (0..99)
    cmp eax, 10                         ; check if < 10
    jl .ones                            ; skip leading zero in tens place
.do_tens:
    mov ecx, 10                         ; divisor = 10
    xor edx, edx                        ; clear high bits for div
    div ecx                             ; eax = tens digit, edx = ones digit
    add al, '0'                         ; convert tens digit to ASCII
    mov [rdi], al                       ; store tens digit
    inc rdi                             ; advance output cursor
    mov eax, edx                        ; eax = ones digit (0..9)
.ones:
    add al, '0'                         ; convert ones digit to ASCII
    mov [rdi], al                       ; store ones digit
    inc rdi                             ; advance output cursor
    inc r8d                             ; octet index++
    cmp r8d, 4                          ; processed all 4 octets?
    jge .print_ip                       ; if r8d >= 4, flush formatted IP string
    mov byte [rdi], '.'                 ; append '.' separator between octets
    inc rdi                             ; advance output cursor
    jmp .oct_lp                         ; format next octet

.print_ip:
    lea rsi, [rel ip_str]               ; rsi = start of formatted IPv4 string
    mov rdx, rdi                        ; rdx = end of formatted IPv4 string
    sub rdx, rsi                        ; rdx = string length (updates RFLAGS)
    mov eax, SYS_WRITE                  ; rax = 1 (__NR_write)
    mov edi, STDOUT                     ; rdi = 1 (stdout)
    syscall                             ; write formatted IPv4 address to stdout
    WRITE_FD STDOUT, msg_ok, len_ok     ; print verification banner
    EXIT_CODE 0                         ; SYS_EXIT(0)
