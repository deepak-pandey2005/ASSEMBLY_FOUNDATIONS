; ==============================================================================
; projects/06_sha256_hasher/sha256_opt.asm
; Optimized x86-64 SHA-256 (AVX2 Big-Endian Byte-Swap + BMI2 RORX + Unrolled)
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 BSWAP + BMI2 RORX + Unrolled 8-Reg Window)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | 1. Init: VMOVDQU YMM0, [init_H] -> VMOVDQA [state_H], YMM0 (1 store!)   |
;  | 2. Pad message into padded_msg (64-byte blocks + 0x80 + 64-bit BE len)  |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== 64-BYTE BLOCK LOOP (.block_loop) ===================+
;  |  A. AVX2 Byte-Swap W[0..15]:                                            |
;  |       VMOVDQU YMM0=[block+0..31], YMM1=[block+32..63]                   |
;  |       VPSHUFB YMM0/1, bswap_mask -> VMOVDQA [W_schedule]                |
;  |  B. BMI2 W[16..63] Expansion (RORX avoids EFLAGS dependency stalls):    |
;  |       RORX EDX, EAX, 7 ^ RORX EBX, EAX, 18 ^ SHR EAX, 3  -> s0          |
;  |       RORX EBX, EAX, 17^ RORX ESI, EAX, 19 ^ SHR EAX, 10 -> s1          |
;  |  C. 64 Unrolled Compression Rounds (%rep 8 x 8 rounds):                 |
;  |       Register window rotates at assemble time (r8d..r15d) -> 0 MOVs!   |
;  |       SHA256_ROUND uses RORX (non-destructive 3-operand rotate)         |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 3. VZEROUPPER -> hex_chars[R8] nibble lookup -> WRITE_FD -> EXIT_CODE 0 |
;  +-------------------------------------------------------------------------+
;
; Byte-by-Byte 64-Byte SHA-256 Block & Padding Layout (FIPS 180-4):
;   [0..L-1]      : Message bytes (L bytes)
;   [L]           : 0x80 (1-bit '1' followed by 7 '0' bits)
;   [L+1..55 mod] : 0x00 padding bytes until (total_len % 64) == 56
;   [56..63 mod]  : 64-bit Big-Endian bit length (L * 8)
; ==============================================================================

%include "../../lib/io.inc"

global _start

section .data
    title_banner    db "+================================================+", 10
                    db "| [OPT AVX2+BMI2] x86-64 ASSEMBLY SHA-256 HASHER |", 10
                    db "+================================================+", 10
    len_title       equ $ - title_banner

    msg_result      db "[+] SHA-256: "
    len_result      equ $ - msg_result

    align 32
    bswap_mask:
        db 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12
        db 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12

    align 4
    init_H:
        dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
        dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

    align 4
    K_constants:
        dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
        dd 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
        dd 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
        dd 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
        dd 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
        dd 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
        dd 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
        dd 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
        dd 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
        dd 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
        dd 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
        dd 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
        dd 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
        dd 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
        dd 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
        dd 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

    hex_chars: db "0123456789abcdef"

section .bss
    alignb 32
    in_buf:          resb 65536
    alignb 32
    padded_msg:      resb 65664
    alignb 32
    state_H:         resd 8
    alignb 32
    W_schedule:      resd 64
    hex_digest:      resb 65

; ------------------------------------------------------------------------------
; Macro: SHA256_ROUND a, b, c, d, e, f, g, h, round_idx
; Uses BMI2 non-destructive RORX to eliminate register-copy MOVs.
; ------------------------------------------------------------------------------
%macro SHA256_ROUND 9
    ; T1 = h + Sigma1(e) + Ch(e, f, g) + K[i] + W[i]
    rorx eax, %5, 6
    rorx ebx, %5, 11
    xor  eax, ebx
    rorx ebx, %5, 25
    xor  eax, ebx                       ; eax = Sigma1(e)

    mov  ebx, %5
    and  ebx, %6                        ; e & f
    mov  ecx, %5
    not  ecx
    and  ecx, %7                        ; (~e) & g
    xor  ebx, ecx                       ; ebx = Ch(e, f, g)

    add  eax, %8                        ; + h
    add  eax, ebx                       ; + Ch
    add  eax, [rsi + (%9) * 4]          ; + K[i]
    add  eax, [rdi + (%9) * 4]          ; + W[i] -> eax = T1

    add  %4, eax                        ; d += T1

    ; T2 = Sigma0(a) + Maj(a, b, c)
    rorx ebx, %1, 2
    rorx ecx, %1, 13
    xor  ebx, ecx
    rorx ecx, %1, 22
    xor  ebx, ecx                       ; ebx = Sigma0(a)

    mov  ecx, %1
    and  ecx, %2                        ; a & b
    mov  edx, %1
    or   edx, %2                        ; a | b
    and  edx, %3                        ; (a | b) & c
    or   ecx, edx                       ; Maj(a, b, c) = (a&b) | ((a|b)&c)

    add  eax, ebx                       ; T1 + Sigma0(a)
    add  eax, ecx                       ; + Maj(a, b, c)
    mov  %8, eax                        ; h becomes new 'a' in rotated window
%endmacro

section .text

_start:
    WRITE_FD STDOUT, title_banner, len_title

    ; Read entire message up to 64 KB
    xor r12, r12
    lea rsi, [rel in_buf]
.read_more:
    mov eax, SYS_READ
    xor edi, edi
    lea rsi, [rel in_buf]
    add rsi, r12
    mov edx, 65536
    sub edx, r12d
    jle .read_done
    syscall
    cmp rax, 0
    jle .read_done
    add r12, rax
    jmp .read_more
.read_done:

    ; Initialize state_H with AVX2 single-store
    vmovdqu ymm0, [rel init_H]
    vmovdqa [rel state_H], ymm0

    ; Copy message to padded_msg, append 0x80, zero-pad to 56 mod 64, append BE bitlen
    lea rsi, [rel in_buf]
    lea rdi, [rel padded_msg]
    mov rcx, r12
    rep movsb
    mov byte [rdi], 0x80
    inc rdi

    mov rax, r12
    inc rax
.pad_zero:
    mov rdx, rax
    and rdx, 63
    cmp rdx, 56
    je .append_len
    mov byte [rdi], 0
    inc rdi
    inc rax
    jmp .pad_zero

.append_len:
    mov rbx, r12
    shl rbx, 3
    bswap rbx
    mov [rdi], rbx
    add rax, 8
    shr rax, 6                          ; rax = block count

    mov rbp, rax                        ; rbp = blocks remaining
    lea r15, [rel padded_msg]           ; r15 = current block ptr
    vmovdqa ymm15, [rel bswap_mask]

.block_loop:
    test rbp, rbp
    jz .done_blocks

    ; 1. Load & Big-Endian swap W[0..15] in 2 AVX2 instructions!
    vmovdqu ymm0, [r15]                 ; Load bytes [0..31] of 64-byte block
    vmovdqu ymm1, [r15 + 32]            ; Load bytes [32..63] of 64-byte block
    vpshufb ymm0, ymm0, ymm15           ; Byte-swap 8 x 32-bit dwords in parallel
    vpshufb ymm1, ymm1, ymm15           ; Byte-swap remaining 8 x 32-bit dwords
    vmovdqa [rel W_schedule], ymm0      ; Store W[0..7] (32-byte aligned)
    vmovdqa [rel W_schedule + 32], ymm1 ; Store W[8..15]

    ; 2. Expand W[16..63] with BMI2 RORX
    lea rdi, [rel W_schedule]           ; RDI = base of W[0..63]
    mov rcx, 16                         ; RCX = t (16..63)
.expand_w:
    mov  eax, [rdi + (rcx - 15) * 4]    ; Load W[t-15]
    rorx edx, eax, 7                    ; BMI2: EDX = ROR(EAX, 7) without clobbering EAX or RFLAGS
    rorx ebx, eax, 18                   ; BMI2: EBX = ROR(EAX, 18)
    xor  edx, ebx
    shr  eax, 3                         ; EAX = W[t-15] >> 3
    xor  edx, eax                       ; EDX = s0

    mov  eax, [rdi + (rcx - 2) * 4]     ; Load W[t-2]
    rorx ebx, eax, 17                   ; BMI2: EBX = ROR(EAX, 17)
    rorx esi, eax, 19                   ; BMI2: ESI = ROR(EAX, 19)
    xor  ebx, esi
    shr  eax, 10                        ; EAX = W[t-2] >> 10
    xor  ebx, eax                       ; EBX = s1

    mov  eax, [rdi + (rcx - 16) * 4]    ; W[t-16]
    add  eax, edx                       ; + s0
    add  eax, [rdi + (rcx - 7) * 4]     ; + W[t-7]
    add  eax, ebx                       ; + s1
    mov  [rdi + rcx * 4], eax           ; Store W[t]
    inc  rcx
    cmp  rcx, 64
    jne  .expand_w

    ; 3. 64 Compression Rounds (unrolled in 8-round window rotations -> zero swaps!)
    push rbp
    push r15
    lea rsi, [rel state_H]
    mov r8d,  [rsi + 0]
    mov r9d,  [rsi + 4]
    mov r10d, [rsi + 8]
    mov r11d, [rsi + 12]
    mov r12d, [rsi + 16]
    mov r13d, [rsi + 20]
    mov r14d, [rsi + 24]
    mov r15d, [rsi + 28]
    lea rsi, [rel K_constants]
    lea rdi, [rel W_schedule]

    %assign i 0
    %rep 8
        SHA256_ROUND r8d,  r9d,  r10d, r11d, r12d, r13d, r14d, r15d, i+0
        SHA256_ROUND r15d, r8d,  r9d,  r10d, r11d, r12d, r13d, r14d, i+1
        SHA256_ROUND r14d, r15d, r8d,  r9d,  r10d, r11d, r12d, r13d, i+2
        SHA256_ROUND r13d, r14d, r15d, r8d,  r9d,  r10d, r11d, r12d, i+3
        SHA256_ROUND r12d, r13d, r14d, r15d, r8d,  r9d,  r10d, r11d, i+4
        SHA256_ROUND r11d, r12d, r13d, r14d, r15d, r8d,  r9d,  r10d, i+5
        SHA256_ROUND r10d, r11d, r12d, r13d, r14d, r15d, r8d,  r9d,  i+6
        SHA256_ROUND r9d,  r10d, r11d, r12d, r13d, r14d, r15d, r8d,  i+7
        %assign i i+8
    %endrep

    lea rsi, [rel state_H]
    add [rsi + 0],  r8d
    add [rsi + 4],  r9d
    add [rsi + 8],  r10d
    add [rsi + 12], r11d
    add [rsi + 16], r12d
    add [rsi + 20], r13d
    add [rsi + 24], r14d
    add [rsi + 28], r15d

    pop r15
    pop rbp
    add r15, 64
    dec rbp
    jmp .block_loop

.done_blocks:
    vzeroupper

    ; Format 8 x 32-bit state words as 64 hex chars + '\n'
    lea rsi, [rel state_H]
    lea rdi, [rel hex_digest]
    lea rbx, [rel hex_chars]
    xor rcx, rcx
.hex_word:
    mov eax, [rsi + rcx*4]
    mov rdx, 8
.hex_nib:
    rol eax, 4
    mov r8d, eax
    and r8d, 0x0F
    mov r9b, [rbx + r8]
    mov [rdi], r9b
    inc rdi
    dec rdx
    jnz .hex_nib
    inc rcx
    cmp rcx, 8
    jne .hex_word
    mov byte [rdi], 10

    WRITE_FD STDOUT, msg_result, len_result
    WRITE_FD STDOUT, hex_digest, 65
    EXIT_CODE 0
