; ==============================================================================
; lib/crypto.inc — Shared Cryptographic Bitwise & Hardware Checksum Macros
; ==============================================================================
%ifndef LIB_CRYPTO_INC
%define LIB_CRYPTO_INC

; Hardware SSE4.2 CRC32C over 8 bytes at [%1] into %2 (32/64-bit)
%macro CRC32C_8B 2
    crc32 %2, qword [%1]
%endmacro

; ChaCha20 scalar quarter-round on 32-bit dword array at [rdi]
%macro CHACHA_QR 4
    mov eax, [rdi + (%1)*4]
    add eax, [rdi + (%2)*4]
    mov [rdi + (%1)*4], eax
    xor eax, [rdi + (%4)*4]
    rol eax, 16
    mov [rdi + (%4)*4], eax

    mov eax, [rdi + (%3)*4]
    add eax, [rdi + (%4)*4]
    mov [rdi + (%3)*4], eax
    xor eax, [rdi + (%2)*4]
    rol eax, 12
    mov [rdi + (%2)*4], eax

    mov eax, [rdi + (%1)*4]
    add eax, [rdi + (%2)*4]
    mov [rdi + (%1)*4], eax
    xor eax, [rdi + (%4)*4]
    rol eax, 8
    mov [rdi + (%4)*4], eax

    mov eax, [rdi + (%3)*4]
    add eax, [rdi + (%4)*4]
    mov [rdi + (%3)*4], eax
    xor eax, [rdi + (%2)*4]
    rol eax, 7
    mov [rdi + (%2)*4], eax
%endmacro

%endif
