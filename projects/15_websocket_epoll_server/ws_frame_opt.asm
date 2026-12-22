; ==============================================================================
; projects/15_websocket_epoll_server/ws_frame_opt.asm
; AVX2 32-Byte-at-a-Time RFC 6455 WebSocket Frame Unmasker (vpbroadcastd + vpxor)
; ==============================================================================
;
; CPU EXECUTION & AVX2 SIMD LANE DIAGRAM:
; +--------------------------------------------------------------------------+
; | RFC 6455 FRAME: [0x81][0x8C][K0 K1 K2 K3][12B Masked Payload]            |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | AVX2 256-BIT UNMASKING:                                                  |
; |   vpbroadcastd ymm15, [rsi + 2]                                          |
; |     -> ymm15 = [K3 K2 K1 K0 | K3 K2 K1 K0 | ... (8 x 32-bit lanes)]      |
; |   vmovdqu      ymm0,  [r8]  (32 bytes of masked payload)                 |
; |   vpxor        ymm0,  ymm0, ymm15  (32 parallel bytewise XORs in 1 cycle)|
; |   vmovdqu      [rdi], ymm0  -> out_buf (128B guarded)                    |
; |   vzeroupper                -> clear YMM[255:128] before syscall         |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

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
    lea rsi, [rel ws_frame]             ; rsi = base of RFC 6455 frame
    movzx ecx, byte [rsi + 1]           ; zero-extend byte[1] into 32-bit ecx (zeroes rcx[63:8])
    and ecx, 0x7F                       ; mask out MASK bit (bit 7) -> payload len = 12

    ; Broadcast 4-byte masking key across all 8 dwords of YMM15!
    vpbroadcastd ymm15, [rsi + 2]       ; ymm15 = 8 copies of 32-bit masking key
    lea r8,  [rsi + 6]                  ; r8 = start of masked payload
    lea rdi, [rel out_buf]              ; rdi = unmasked output buffer

    ; Process 32 bytes at a time with vpxor
.avx_loop:
    cmp ecx, 32                         ; remaining bytes < 32? (updates RFLAGS)
    jl .tail_setup
    vmovdqu ymm0, [r8]                  ; unaligned 256-bit load of 32 masked bytes
    vpxor   ymm0, ymm0, ymm15           ; 32-byte parallel XOR unmasking
    vmovdqu [rdi], ymm0                 ; store 32 unmasked bytes
    add r8, 32
    add rdi, 32
    sub ecx, 32                         ; remaining -= 32
    jmp .avx_loop

.tail_setup:
    test ecx, ecx                       ; any tail bytes (1..31)? (sets ZF)
    jz .done
    ; Tail <= 31 bytes: single 32-byte vpxor into out_buf (buffer has 128B guard)
    vmovdqu ymm0, [r8]
    vpxor   ymm0, ymm0, ymm15
    vmovdqu [rdi], ymm0

.done:
    vzeroupper                          ; avoid AVX-SSE transition penalty before syscalls
    WRITE_FD STDOUT, msg_pfx, len_pfx
    WRITE_FD STDOUT, out_buf, 12
    WRITE_FD STDOUT, nl, 1
    EXIT_CODE 0
