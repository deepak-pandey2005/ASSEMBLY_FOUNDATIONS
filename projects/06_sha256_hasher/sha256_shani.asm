; ==============================================================================
; projects/06_sha256_hasher/sha256_shani.asm
; Hardware-Accelerated Intel SHA-NI (sha256rnds2 / sha256msg1 / sha256msg2)
; Run natively on SHA-NI CPUs or via: qemu-x86_64 -cpu max ./sha256_shani
; ==============================================================================
; CPU EXECUTION VISUALIZATION (Intel SHA-NI Hardware Pipeline)
; ==============================================================================
;
;  Byte-by-Byte SHA-NI XMM State Mapping:
;    STATE0 (xmm1): [ A (127:96) | B (95:64) | E (63:32) | F (31:0) ]
;    STATE1 (xmm2): [ C (127:96) | D (95:64) | G (63:32) | H (31:0) ]
;    MSG0..3      : XMM4..XMM7 holding W[0..15] (PSHUFB BE->LE)
;    XMM0         : Implicit operand to SHA256RNDS2 (holds W[i..i+1] + K[i..i+1])
;
;  +-------------------------------------------------------------------------+
;  | 1. Pack init_H[0..7] -> XMM1 (STATE0=[A,B,E,F]), XMM2 (STATE1=[C,D,G,H])|
;  | 2. Pad message into 64-byte blocks                                      |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== HARDWARE SHA-NI BLOCK LOOP (.block_loop) ===========+
;  |  Save STATE0->XMM8, STATE1->XMM9; Load & PSHUFB 64B -> XMM4..XMM7       |
;  |                                                                         |
;  |  Per 4-Round Hardware Step (SHANI_4ROUNDS):                             |
;  |    XMM0 = W[i..i+3] + K[i..i+3]                                         |
;  |    SHA256RNDS2 XMM2, XMM1  (executes 2 SHA-256 rounds using XMM0[63:0]) |
;  |    PSHUFD XMM0, XMM0, 0x0E (move high 64 bits W[i+2..i+3] to XMM0[63:0])|
;  |    SHA256RNDS2 XMM1, XMM2  (executes next 2 SHA-256 rounds)             |
;  |    SHA256MSG1 + PALIGNR + PADDD + SHA256MSG2 (hardware W[t] expansion)  |
;  |                                                                         |
;  |  Accumulate: PADDD XMM1, XMM8; PADDD XMM2, XMM9                         |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 3. Unpack XMM1/XMM2 -> state_H[0..7] -> hex_digest -> WRITE_FD -> EXIT  |
;  +-------------------------------------------------------------------------+
; ==============================================================================

%include "../../lib/io.inc"

global _start

section .data
    title_banner    db "+================================================+", 10
                    db "| [SHA-NI HW] x86-64 ASSEMBLY SHA-256 HASHER CLI |", 10
                    db "+================================================+", 10
    len_title       equ $ - title_banner

    msg_result      db "[+] SHA-256: "
    len_result      equ $ - msg_result

    align 16
    bswap_mask128:  db 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12
    shuf_abef_1:    db 12,13,14,15, 8,9,10,11, 4,5,6,7, 0,1,2,3

    align 4
    init_H:
        dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
        dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

    align 16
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
    alignb 16
    in_buf:     resb 65536
    alignb 16
    padded_msg: resb 65664
    alignb 16
    state_H:    resd 8
    hex_digest: resb 65

section .text

_start:
    WRITE_FD STDOUT, title_banner, len_title

    xor r12, r12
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

    ; Load initial state H0..H7 into SHA-NI STATE0=[A,B,E,F], STATE1=[C,D,G,H]
    ; init_H = [H0,H1,H2,H3] (xmm8) and [H4,H5,H6,H7] (xmm9)
    movdqa xmm8, [rel init_H]           ; [H3, H2, H1, H0]
    movdqa xmm9, [rel init_H + 16]      ; [H7, H6, H5, H4]
    ; Pack [H0, H1, H4, H5] into STATE0 (A=H0 at bits 127:96, B=H1, E=H4, F=H5)
    pshufd xmm1, xmm8, 0x1B             ; [H0, H1, H2, H3]
    pshufd xmm2, xmm9, 0x1B             ; [H4, H5, H6, H7]
    movdqa xmm3, xmm1
    palignr xmm1, xmm2, 8               ;Wait: let's use punpcklqdq cleanly!
    ; Simpler:
    ; xmm8 = [D, C, B, A] -> pshufd 0xB1 = [C, D, A, B] -> pshufd 0x1B = [A, B, C, D]
    ; Let's construct STATE0=[A,B,E,F] and STATE1=[C,D,G,H] explicitly:
    movdqa xmm10, [rel init_H]          ; [D, C, B, A]
    movdqa xmm11, [rel init_H + 16]     ; [H, G, F, E]
    punpcklqdq xmm11, xmm10             ; [B, A, F, E] -> no, low64(xmm11)=[F,E], low64(xmm10)=[B,A] -> [B, A, F, E]
    ; Wait: punpcklqdq dst, src puts dst[63:0] in [63:0] and src[63:0] in [127:64]!
    ; So xmm11 has [B, A, F, E], and pshufd 0xB1 swaps pairs -> [A, B, E, F] = STATE0!
    pshufd xmm1, xmm11, 0xB1            ; STATE0 = [A, B, E, F]
    movdqa xmm11, [rel init_H + 16]     ; [H, G, F, E]
    punpckhqdq xmm11, xmm10             ; [D, C, H, G]
    pshufd xmm2, xmm11, 0xB1            ; STATE1 = [C, D, G, H]

    ; Pad message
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
    shr rax, 6                          ; rbp = blocks
    mov rbp, rax
    lea r15, [rel padded_msg]
    movdqa xmm14, [rel bswap_mask128]
    lea r14, [rel K_constants]

.block_loop:
    test rbp, rbp
    jz .done_blocks

    movdqa xmm8, xmm1                   ; Save initial STATE0 [A,B,E,F] for post-block add
    movdqa xmm9, xmm2                   ; Save initial STATE1 [C,D,G,H] for post-block add

    ; Load 64-byte block into xmm4..xmm7 (MSG0..MSG3) and byte-swap
    movdqu xmm4, [r15]                  ; MSG0 = bytes 0..15
    movdqu xmm5, [r15 + 16]             ; MSG1 = bytes 16..31
    movdqu xmm6, [r15 + 32]             ; MSG2 = bytes 32..47
    movdqu xmm7, [r15 + 48]             ; MSG3 = bytes 48..63
    pshufb xmm4, xmm14                  ; Big-endian -> little-endian 32-bit words
    pshufb xmm5, xmm14
    pshufb xmm6, xmm14
    pshufb xmm7, xmm14

    ; Rounds 0..3 (MSG0)
    movdqa     xmm0, xmm4               ; XMM0 = W[0..3]
    paddd      xmm0, [r14 + 0]          ; XMM0 = W[0..3] + K[0..3]
    sha256rnds2 xmm2, xmm1              ; Hardware rounds 0..1 (reads implicit XMM0[63:0])
    pshufd     xmm0, xmm0, 0x0E         ; Shift upper 64 bits W[2..3]+K[2..3] into XMM0[63:0]
    sha256rnds2 xmm1, xmm2              ; Hardware rounds 2..3

    ; Rounds 4..7 (MSG1) + schedule MSG0 for rounds 16..19
    movdqa     xmm0, xmm5               ; XMM0 = W[4..7]
    paddd      xmm0, [r14 + 16]         ; XMM0 = W[4..7] + K[4..7]
    sha256rnds2 xmm2, xmm1              ; Hardware rounds 4..5
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2              ; Hardware rounds 6..7
    sha256msg1 xmm4, xmm5               ; Partial schedule: W[t-16] + s0(W[t-15])

    ; Rounds 8..11 (MSG2) + schedule MSG1
    movdqa     xmm0, xmm6               ; XMM0 = W[8..11]
    paddd      xmm0, [r14 + 32]         ; XMM0 = W[8..11] + K[8..11]
    sha256rnds2 xmm2, xmm1              ; Hardware rounds 8..9
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2              ; Hardware rounds 10..11
    sha256msg1 xmm5, xmm6               ; Partial schedule for MSG1

    ; Rounds 12..15 (MSG3) + finish MSG0 + start MSG2
    movdqa     xmm0, xmm7               ; XMM0 = W[12..15]
    paddd      xmm0, [r14 + 48]         ; XMM0 = W[12..15] + K[12..15]
    sha256rnds2 xmm2, xmm1              ; Hardware rounds 12..13
    movdqa     xmm3, xmm7
    palignr    xmm3, xmm6, 4            ; Extract W[t-7] vector across MSG3:MSG2
    paddd      xmm4, xmm3               ; Add W[t-7] to MSG0
    sha256msg2 xmm4, xmm7               ; Finalize W[16..19] = + s1(W[t-2])
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2              ; Hardware rounds 14..15
    sha256msg1 xmm6, xmm7               ; Partial schedule for MSG2

    ; Macro for 4-round + message-schedule step (rounds 16..47)
    %macro SHANI_4ROUNDS 5
        ; %1=cur, %2=prev1(i-4), %3=prev2(i-8), %4=next_to_finish, %5=k_off
        movdqa     xmm0, %1
        paddd      xmm0, [r14 + %5]
        sha256rnds2 xmm2, xmm1
        movdqa     xmm3, %1
        palignr    xmm3, %2, 4
        paddd      %4, xmm3
        sha256msg2 %4, %1
        pshufd     xmm0, xmm0, 0x0E
        sha256rnds2 xmm1, xmm2
        sha256msg1 %2, %1
    %endmacro

    SHANI_4ROUNDS xmm4, xmm7, xmm6, xmm5, 64
    SHANI_4ROUNDS xmm5, xmm4, xmm7, xmm6, 80
    SHANI_4ROUNDS xmm6, xmm5, xmm4, xmm7, 96
    SHANI_4ROUNDS xmm7, xmm6, xmm5, xmm4, 112
    SHANI_4ROUNDS xmm4, xmm7, xmm6, xmm5, 128
    SHANI_4ROUNDS xmm5, xmm4, xmm7, xmm6, 144
    SHANI_4ROUNDS xmm6, xmm5, xmm4, xmm7, 160
    SHANI_4ROUNDS xmm7, xmm6, xmm5, xmm4, 176
    SHANI_4ROUNDS xmm4, xmm7, xmm6, xmm5, 192

    ; Rounds 52..55
    movdqa     xmm0, xmm5
    paddd      xmm0, [r14 + 208]
    sha256rnds2 xmm2, xmm1
    movdqa     xmm3, xmm5
    palignr    xmm3, xmm4, 4
    paddd      xmm6, xmm3
    sha256msg2 xmm6, xmm5
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2

    ; Rounds 56..59
    movdqa     xmm0, xmm6
    paddd      xmm0, [r14 + 224]
    sha256rnds2 xmm2, xmm1
    movdqa     xmm3, xmm6
    palignr    xmm3, xmm5, 4
    paddd      xmm7, xmm3
    sha256msg2 xmm7, xmm6
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2

    ; Rounds 60..63
    movdqa     xmm0, xmm7
    paddd      xmm0, [r14 + 240]
    sha256rnds2 xmm2, xmm1
    pshufd     xmm0, xmm0, 0x0E
    sha256rnds2 xmm1, xmm2

    ; Accumulate block state
    paddd xmm1, xmm8
    paddd xmm2, xmm9

    add r15, 64
    dec rbp
    jmp .block_loop

.done_blocks:
    ; Unpack STATE0=[A,B,E,F], STATE1=[C,D,G,H] back to [H0..H7]
    pshufd xmm1, xmm1, 0xB1             ; [B, A, F, E]
    pshufd xmm2, xmm2, 0xB1             ; [D, C, H, G]
    movdqa xmm3, xmm1
    punpckhqdq xmm3, xmm2               ; [D, C, B, A] = H0..H3
    punpcklqdq xmm1, xmm2               ; [H, G, F, E] = H4..H7
    movdqa [rel state_H], xmm3
    movdqa [rel state_H + 16], xmm1

    ; Format hex digest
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
