; ==============================================================================
; lib/net.inc — Shared Linux Socket, epoll & Network Byte-Order Constants
; ==============================================================================
;
; CPU & KERNEL EXECUTION VISUAL: NON-BLOCKING SOCKET + EPOLL EVENT LOOP
; ------------------------------------------------------------------------------
;   User Space (x86-64 CPU)                Linux Kernel Network Stack
;   ┌───────────────────────────────┐      ┌─────────────────────────────────┐
;   │ socket(AF_INET, SOCK_STREAM)  │─────▶│ Allocates struct socket & fd    │
;   │ bind() + listen()             │─────▶│ Moves TCP state -> TCP_LISTEN   │
;   │ epoll_create1() + epoll_ctl() │─────▶│ Registers fd wait-queue hook    │
;   │ epoll_wait(epfd, events, ...) │◀═════│ Sleeps until NIC/TCP wakes fd   │
;   │ accept4(..., SOCK_NONBLOCK)   │─────▶│ Pops ready conn, sets O_NONBLOCK│
;   └───────────────────────────────┘      └─────────────────────────────────┘
;
;   SOCKADDR_IN_ANY(port) Memory Layout (16 bytes, Little-Endian x86-64):
;   [+0..1: AF_INET=2] [+2..3: htons(port) big-endian] [+4..7: 0.0.0.0] [+8..15: 0]
; ==============================================================================
%ifndef LIB_NET_INC
%define LIB_NET_INC

; Linux x86-64 networking & epoll syscall numbers (passed in RAX)
%define SYS_SOCKET        41    ; socket(domain, type, protocol)
%define SYS_CONNECT       42    ; connect(sockfd, addr, addrlen)
%define SYS_ACCEPT        43    ; accept(sockfd, addr, addrlen)
%define SYS_SENDTO        44    ; sendto(sockfd, buf, len, flags, dest_addr, addrlen)
%define SYS_RECVFROM      45    ; recvfrom(sockfd, buf, len, flags, src_addr, addrlen)
%define SYS_BIND          49    ; bind(sockfd, addr, addrlen)
%define SYS_LISTEN        50    ; listen(sockfd, backlog)
%define SYS_SETSOCKOPT    54    ; setsockopt(sockfd, level, optname, optval, optlen)
%define SYS_EPOLL_WAIT    232   ; epoll_wait(epfd, events, maxevents, timeout)
%define SYS_EPOLL_CTL     233   ; epoll_ctl(epfd, op, fd, event)
%define SYS_ACCEPT4       288   ; accept4(sockfd, addr, addrlen, flags)
%define SYS_EPOLL_CREATE1 291   ; epoll_create1(flags)

; Socket & Epoll Bitflags
%define AF_INET           2     ; IPv4 Internet protocols
%define SOCK_STREAM       1     ; Sequenced, reliable TCP stream
%define SOCK_DGRAM        2     ; Connectionless UDP datagrams
%define SOCK_NONBLOCK     0x800 ; O_NONBLOCK (returns -EAGAIN instead of sleeping)
%define SOL_SOCKET        1     ; Socket-level option layer
%define SO_REUSEADDR      2     ; Allow immediate rebind of TIME_WAIT local ports
%define SO_REUSEPORT      15    ; Kernel load-balances accept() across worker threads
%define EPOLL_CTL_ADD     1     ; Add fd to epoll interest list
%define EPOLL_CTL_DEL     2     ; Remove fd from epoll interest list
%define EPOLLIN           1     ; Wake when fd has readable data / pending accept

; Emit 16-byte IPv4 sockaddr_in for port %1 (host order) on 0.0.0.0.
; Assembler swaps port bytes at assemble time so CPU reads network big-endian.
%macro SOCKADDR_IN_ANY 1
    dw AF_INET                                      ; sin_family = AF_INET (2)
    dw ((%1 & 0xFF) << 8) | ((%1 >> 8) & 0xFF)      ; sin_port = htons(%1)
    dd 0                                            ; sin_addr = INADDR_ANY (0.0.0.0)
    dq 0                                            ; sin_zero[8] padding
%endmacro

%endif
