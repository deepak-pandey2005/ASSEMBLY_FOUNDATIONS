; ==============================================================================
; projects/15_websocket_epoll_server/ws_frame_unopt.asm
; Unoptimized Baseline: RFC 6455 WebSocket Frame Parser & Scalar XOR Unmasker
; ==============================================================================
; Byte-by-Byte RFC 6455 WebSocket Frame Header (Client -> Server masked):
;   [0] FIN(1) | RSV(3) | Opcode(4)   (0x81 = FIN + Text Frame)
;   [1] MASK(1)| PayloadLen(7)        (bit 7 = 1, len <= 125)
;   [2..5] 32-bit Masking-Key (4 bytes)
;   [6..]  Masked Payload: plain[i] = masked[i] ^ mask[i % 4]
;
; CPU EXECUTION & SCALAR UNMASKING DIAGRAM:
; +--------------------------------------------------------------------------+
; | rdx = byte index (0..11)                                                 |
; | rax = rdx & 3  (fast modulo-4 index into 4-byte masking key at rbx)      |
; | r9b = masked[r8 + rdx]  ^  mask_key[rbx + rax]  ->  out_buf[rdi + rdx]   |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

section .data
    ; Masked frame: FIN=1, Op=1 (0x81), MASK=1, Len=12 (0x8C), Key=0x37FA213D, Payload="Hello WS123!"
    ws_frame:
        db 0x81, 0x8C, 0x37, 0xFA, 0x21, 0x3D
        db ('H'^0x37), ('e'^0xFA), ('l'^0x21), ('l'^0x3D)
        db ('o'^0x37), (' '^0xFA), ('W'^0x21), ('S'^0x3D)
        db ('1'^0x37), ('2'^0xFA), ('3'^0x21), ('!'^0x3D)
    msg_pfx: db "[+] [UNOPT WS] Unmasked RFC 6455 payload: "
    len_pfx: equ $ - msg_pfx
    nl:      db 10

section .bss
    out_buf: resb 128

section .text
global _start
_start:
    lea rsi, [rel ws_frame]             ; rsi = base of RFC 6455 frame
    movzx ecx, byte [rsi + 1]           ; zero-extend byte[1] into 32-bit ecx (zeroes rcx[63:8])
    and ecx, 0x7F                       ; payload length = 12
    lea rbx, [rsi + 2]                  ; rbx = 4-byte mask key
    lea r8,  [rsi + 6]                  ; r8 = masked payload
    lea rdi, [rel out_buf]              ; rdi = output buffer

    xor rdx, rdx                        ; rdx = byte index (0..11)
.unmask:
    cmp rdx, rcx                        ; rdx >= payload_len? (updates RFLAGS)
    jge .done
    mov rax, rdx
    and rax, 3                          ; rax = rdx % 4 (key byte index)
    mov r9b, [r8 + rdx]                 ; load 1 masked payload byte
    xor r9b, [rbx + rax]                ; XOR with mask[rdx % 4]
    mov [rdi + rdx], r9b                ; store unmasked byte
    inc rdx
    jmp .unmask

.done:
    WRITE_FD STDOUT, msg_pfx, len_pfx
    WRITE_FD STDOUT, out_buf, 12
    WRITE_FD STDOUT, nl, 1
    EXIT_CODE 0
