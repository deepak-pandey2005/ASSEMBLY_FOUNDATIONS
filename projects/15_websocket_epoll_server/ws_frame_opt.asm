; ==============================================================================
; projects/15_websocket_epoll_server/ws_frame_opt.asm
; AVX2 32-Byte-at-a-Time RFC 6455 WebSocket Frame Unmasker (vpbroadcastd + vpxor)
; ==============================================================================
%include "../common/io_helpers.inc"

section .data
    align 32
    ws_frame:
        db 0x81, 0x8C, 0x37, 0xFA, 0x21, 0x3D
        db ('H'^0x37), ('e'^0xFA), ('l'^0x21), ('l'^0x3D)
        db ('o'^0x37), (' '^0xFA), ('W'^0x21), ('S'^0x3D)
        db ('1'^0x37), ('2'^0xFA), ('3'^0x21), ('!'^0x3D)
        times 32 db 0
    msg_pfx: db "[+] [OPT AVX2 WS] Unmasked RFC 6455 payload: "
    len_pfx: equ $ - msg_pfx
    nl:      db 10

section .bss
    alignb 32
    out_buf: resb 128

section .text
global _start
_start:
    lea rsi, [rel ws_frame]
    movzx ecx, byte [rsi + 1]
    and ecx, 0x7F                       ; payload len

    ; Broadcast 4-byte masking key across all 8 dwords of YMM15!
    vpbroadcastd ymm15, [rsi + 2]
    lea r8,  [rsi + 6]
    lea rdi, [rel out_buf]

    ; Process 32 bytes at a time with vpxor
.avx_loop:
    cmp ecx, 32
    jl .tail_setup
    vmovdqu ymm0, [r8]
    vpxor   ymm0, ymm0, ymm15
    vmovdqu [rdi], ymm0
    add r8, 32
    add rdi, 32
    sub ecx, 32
    jmp .avx_loop

.tail_setup:
    test ecx, ecx
    jz .done
    ; Tail <= 31 bytes: single 32-byte vpxor into out_buf (buffer has 128B guard)
    vmovdqu ymm0, [r8]
    vpxor   ymm0, ymm0, ymm15
    vmovdqu [rdi], ymm0

.done:
    vzeroupper
    WRITE_FD STDOUT, msg_pfx, len_pfx
    WRITE_FD STDOUT, out_buf, 12
    WRITE_FD STDOUT, nl, 1
    EXIT_CODE 0
