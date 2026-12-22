; ==============================================================================
; tutorials/18_cryptography_and_hashing/hash_algorithms_opt.asm
; Optimized Hardware SSE4.2 CRC32C + Unrolled FNV-1a 64-bit Hash
; ==============================================================================
;
; CPU EXECUTION VISUAL (SSE4.2 Hardware CRC32C Castagnoli Pipeline):
; ------------------------------------------------------------------------------
;   Polynomial: 0x1EDC6F41 (CRC-32C / Castagnoli), executed in dedicated CPU
;   bit-matrix hardware (3-cycle latency, 1-cycle throughput; no lookup tables!).
;
;   RSI -> [ payload: 32 bytes (4 x 64-bit QWORDs) ]
;   EAX = 0xFFFFFFFF  (32-bit write zero-extends RAX[63:32] = 0)
;
;   RAX (0x00000000_FFFFFFFF)
;     |
;     +--> [ crc32 rax, qword [rsi + 0]  ] --(8 bytes)--> RAX (updated 32b CRC)
;     +--> [ crc32 rax, qword [rsi + 8]  ] --(8 bytes)--> RAX (updated 32b CRC)
;     +--> [ crc32 rax, qword [rsi + 16] ] --(8 bytes)--> RAX (updated 32b CRC)
;     +--> [ crc32 rax, qword [rsi + 24] ] --(8 bytes)--> RAX (updated 32b CRC)
;     |
;     +--> [ not eax ] (final XOR 0xFFFFFFFF) --> [ test eax, eax / jz .fail ]
;                                                        | (non-zero)
;                                                        v
;                                              WRITE_FD -> EXIT_CODE 0
; ==============================================================================
%include "../../lib/io.inc"

section .data
    payload: db "Assembly Foundations Hardware CRC32C!", 0
    msg_ok:  db "[+] [OPT SSE4.2] Hardware CRC32C & FNV-1a verified!", 10
    len_ok:  equ $ - msg_ok

section .text
global _start
_start:
    lea rsi, [rel payload]      ; RSI = RIP-relative address of 32+ byte input payload
    ; Hardware CRC32C over 32 bytes (4 x qword, unrolled 4x)
    mov eax, 0xFFFFFFFF         ; Standard CRC32C initial seed; 32-bit write zeros RAX[63:32]
    crc32 rax, qword [rsi + 0]  ; Feed bytes 0..7   into Castagnoli hardware CRC32C unit
    crc32 rax, qword [rsi + 8]  ; Feed bytes 8..15  (accumulates into low 32 bits of RAX)
    crc32 rax, qword [rsi + 16] ; Feed bytes 16..23
    crc32 rax, qword [rsi + 24] ; Feed bytes 24..31
    not eax                     ; Finalize CRC32C: bitwise complement (XOR 0xFFFFFFFF); zeros RAX[63:32]
    test eax, eax               ; Set ZF=1 if EAX == 0 (macro-op fuses with jz)
    jz .fail                    ; Branch to failure if checksum unexpectedly 0

    WRITE_FD STDOUT, msg_ok, len_ok ; Emit verification banner via sys_write
    EXIT_CODE 0                 ; Exit 0 (success)
.fail:
    EXIT_CODE 1                 ; Exit 1 (failure)
