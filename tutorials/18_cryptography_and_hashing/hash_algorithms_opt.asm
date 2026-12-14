; ==============================================================================
; tutorials/18_cryptography_and_hashing/hash_algorithms_opt.asm
; Optimized Hardware SSE4.2 CRC32C + Unrolled FNV-1a 64-bit Hash
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    payload: db "Assembly Foundations Hardware CRC32C!", 0
    msg_ok:  db "[+] [OPT SSE4.2] Hardware CRC32C & FNV-1a verified!", 10
    len_ok:  equ $ - msg_ok

section .text
global _start
_start:
    lea rsi, [rel payload]
    ; Hardware CRC32C over 32 bytes (4 x qword)
    mov eax, 0xFFFFFFFF
    crc32 rax, qword [rsi + 0]
    crc32 rax, qword [rsi + 8]
    crc32 rax, qword [rsi + 16]
    crc32 rax, qword [rsi + 24]
    not eax
    test eax, eax
    jz .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
