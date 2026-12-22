; ==============================================================================
; lib/crypto.inc — Shared Cryptographic Bitwise & Hardware Checksum Macros
; ==============================================================================
;
; CPU EXECUTION VISUAL: HARDWARE CRC32C & CHACHA20 ARX QUARTER-ROUND
; ------------------------------------------------------------------------------
;   1) SSE4.2 Hardware CRC32C (1-cycle/3-cycle latency on dedicated ALU port):
;      [RDI] (8 bytes) ──▶ Polynomial GF(2) division (0x1EDC6F41) ──▶ RAX/EAX
;
;   2) ChaCha20 ARX (Add-Rotate-XOR) Quarter Round on 16x32-bit state at [RDI]:
;      a += b; d ^= a; d <<<= 16   ──┐
;      c += d; b ^= c; b <<<= 12   ──┼─▶ 32-bit integer ALU (LEA/ADD + XOR + ROL)
;      a += b; d ^= a; d <<<= 8    ──┤   Note: 32-bit writes to EAX zero RAX[63:32]
;      c += d; b ^= c; b <<<= 7    ──┘
; ==============================================================================
%ifndef LIB_CRYPTO_INC
%define LIB_CRYPTO_INC

; Hardware SSE4.2 CRC32C over 8 bytes at [%1] into %2 (32/64-bit)
; CPU executes Castagnoli polynomial CRC32C directly in silicon (no lookup table).
%macro CRC32C_8B 2
    crc32 %2, qword [%1]    ; Accumulate 64-bit memory operand [%1] into CRC register %2
%endmacro

; ChaCha20 scalar quarter-round on 32-bit dword array at [rdi]
; Parameters: %1=a, %2=b, %3=c, %4=d (dword indices 0..15 in 64-byte state)
; Clobbers: EAX/RAX, RFLAGS (ADD updates CF/ZF/SF/OF; XOR/ROL update flags).
%macro CHACHA_QR 4
    mov eax, [rdi + (%1)*4] ; Load state[a] from L1 cache into EAX
    add eax, [rdi + (%2)*4] ; a += b (32-bit modular addition mod 2^32)
    mov [rdi + (%1)*4], eax ; Store updated state[a]
    xor eax, [rdi + (%4)*4] ; EAX = a ^ d
    rol eax, 16             ; Rotate left 16 bits in ALU barrel shifter
    mov [rdi + (%4)*4], eax ; Store updated state[d]

    mov eax, [rdi + (%3)*4] ; Load state[c]
    add eax, [rdi + (%4)*4] ; c += d
    mov [rdi + (%3)*4], eax ; Store updated state[c]
    xor eax, [rdi + (%2)*4] ; EAX = c ^ b
    rol eax, 12             ; Rotate left 12 bits
    mov [rdi + (%2)*4], eax ; Store updated state[b]

    mov eax, [rdi + (%1)*4] ; Reload state[a]
    add eax, [rdi + (%2)*4] ; a += b
    mov [rdi + (%1)*4], eax ; Store updated state[a]
    xor eax, [rdi + (%4)*4] ; EAX = a ^ d
    rol eax, 8              ; Rotate left 8 bits
    mov [rdi + (%4)*4], eax ; Store updated state[d]

    mov eax, [rdi + (%3)*4] ; Reload state[c]
    add eax, [rdi + (%4)*4] ; c += d
    mov [rdi + (%3)*4], eax ; Store updated state[c]
    xor eax, [rdi + (%2)*4] ; EAX = c ^ b
    rol eax, 7              ; Rotate left 7 bits
    mov [rdi + (%2)*4], eax ; Store updated state[b]
%endmacro

%endif
