; ==============================================================================
; lib/net.inc — Shared Linux Socket, epoll & Network Byte-Order Constants
; ==============================================================================
%ifndef LIB_NET_INC
%define LIB_NET_INC

%define SYS_SOCKET        41
%define SYS_CONNECT       42
%define SYS_ACCEPT        43
%define SYS_SENDTO        44
%define SYS_RECVFROM      45
%define SYS_BIND          49
%define SYS_LISTEN        50
%define SYS_SETSOCKOPT    54
%define SYS_EPOLL_WAIT    232
%define SYS_EPOLL_CTL     233
%define SYS_ACCEPT4       288
%define SYS_EPOLL_CREATE1 291

%define AF_INET           2
%define SOCK_STREAM       1
%define SOCK_DGRAM        2
%define SOCK_NONBLOCK     0x800
%define SOL_SOCKET        1
%define SO_REUSEADDR      2
%define SO_REUSEPORT      15
%define EPOLL_CTL_ADD     1
%define EPOLL_CTL_DEL     2
%define EPOLLIN           1

; Emit 16-byte IPv4 sockaddr_in for port %1 (host order) on 0.0.0.0
%macro SOCKADDR_IN_ANY 1
    dw AF_INET
    dw ((%1 & 0xFF) << 8) | ((%1 >> 8) & 0xFF)
    dd 0
    dq 0
%endmacro

%endif
