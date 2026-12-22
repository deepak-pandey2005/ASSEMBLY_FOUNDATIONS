; ==============================================================================
; Project: b64encode_opt.asm (AVX2 SIMD Streaming Base64 Encoder)
; Description: Vectorized Base64 encoder using Lemire/Mula AVX2 vpshufb algorithm
;              Encodes 24 input bytes -> 32 Base64 chars per loop iteration
;              with 48 KB I/O buffering and scalar tail padding.
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 24-Byte -> 32-Char SIMD Pipeline)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | Hoisted Constants in YMM8..YMM15 (zero memory loads inside .avx2_loop)  |
;  | 48 KB in_buf -> 64 KB out_buf (16x larger I/O buffer reduces syscalls)   |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== AVX2 24B -> 32B LOOP (.avx2_loop) ==================+
;  |  1. Load 24B: VMOVDQU XMM0, [RSI] + VINSERTI128 YMM0, YMM0, [RSI+12], 1 |
;  |  2. Shuffle:  VPSHUFB YMM0, YMM0, YMM8  ([b0,b1,b2] -> [b1,b0,b2,b1])   |
;  |  3. Bit-Split into 32 x 6-bit indices [0..63]:                          |
;  |       YMM1 = (YMM0 & mask_t0) * mul_t0  (VPMULHUW -> c0, c2)            |
;  |       YMM2 = (YMM0 & mask_t1) * mul_t1  (VPMULLW  -> c1, c3)            |
;  |       YMM0 = YMM1 | YMM2                                                |
;  |  4. Branchless ASCII Lookup (no memory gather!):                        |
;  |       YMM1 = VPSUBUSB(YMM0, 51) + ((26 > YMM0) ? 13 : 0)                |
;  |       YMM1 = VPSHUFB(lut_offsets, YMM1)                                 |
;  |       YMM0 = VPADDB(YMM0, YMM1)  --> 32 valid Base64 ASCII chars!       |
;  |  5. Store: VMOVDQU [RDI], YMM0; RSI+=24, RDI+=32, R8+=32, RCX-=24       |
;  +=========================================================================+
;                                      | (RCX < 24)
;                                      v
;  +-------------------------------------------------------------------------+
;  | .scalar_triplet_loop (3B->4B) -> .handle_tail ('=' pad) -> SYS_WRITE    |
;  | .close_all: VZEROUPPER -> SYS_CLOSE(in_fd, out_fd) -> EXIT(0)           |
;  +-------------------------------------------------------------------------+
;
; Byte-by-Byte 32-Bit Pack Layout (after vpshufb):
;   Input 3 bytes : [ b0 ][ b1 ][ b2 ]
;   Shuffled DWORD: [ b1 ][ b0 ][ b2 ][ b1 ]  (little-endian: b1=LSB, b1=MSB)
;   Output 4 bytes: [c0: b0>>2] [c1: b0&3|b1>>4] [c2: b1&F|b2>>6] [c3: b2&3F]
; ==============================================================================

%include "../../lib/io.inc"

section .data
    b64_table:    db "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    in_filename:  db "input.bin", 0
    out_filename: db "output.b64", 0

    msg_done: db "[+] [OPT AVX2] Successfully encoded input.bin -> output.b64!", 10
    len_done: equ $ - msg_done

    err_open: db "[-] Failed to open input file input.bin", 10
    len_open: equ $ - err_open

    BUFFER_SIZE equ 49152               ; 48 KB (multiple of 24 and 3 -> 64 KB out)

    align 32
    shuf_pack:
        db 1, 0, 2, 1,  4, 3, 5, 4,  7, 6, 8, 7,  10, 9, 11, 10
        db 1, 0, 2, 1,  4, 3, 5, 4,  7, 6, 8, 7,  10, 9, 11, 10
    mask_t0:      times 8 dd 0x0FC0FC00
    mul_t0:       times 8 dd 0x04000040
    mask_t1:      times 8 dd 0x003F03F0
    mul_t1:       times 8 dd 0x01000010
    vec_51:       times 32 db 51
    vec_26:       times 32 db 26
    vec_13:       times 32 db 13
    lut_offsets:
        db 71, -4, -4, -4, -4, -4, -4, -4, -4, -4, -4, -19, -16, 65, 0, 0
        db 71, -4, -4, -4, -4, -4, -4, -4, -4, -4, -4, -19, -16, 65, 0, 0

section .bss
    in_fd:   resq 1
    out_fd:  resq 1
    alignb 32
    in_buf:  resb BUFFER_SIZE + 32      ; +32B guard for safe 32-byte SIMD loads
    alignb 32
    out_buf: resb 65536

section .text
global _start

_start:
    ; Open input.bin (O_RDONLY)
    mov eax, SYS_OPEN
    lea rdi, [rel in_filename]
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .err_input
    mov [rel in_fd], rax

    ; Create output.b64 (O_CREAT | O_WRONLY | O_TRUNC, 0644)
    mov eax, SYS_OPEN
    lea rdi, [rel out_filename]
    mov esi, 577
    mov edx, 420
    syscall
    test eax, eax
    js .fatal
    mov [rel out_fd], rax

    ; Hoist AVX2 constants into YMM8..YMM15
    vmovdqa ymm8,  [rel shuf_pack]
    vmovdqa ymm9,  [rel mask_t0]
    vmovdqa ymm10, [rel mul_t0]
    vmovdqa ymm11, [rel mask_t1]
    vmovdqa ymm12, [rel mul_t1]
    vmovdqa ymm13, [rel vec_51]
    vmovdqa ymm14, [rel vec_26]
    vmovdqa ymm15, [rel lut_offsets]

.stream_loop:
    mov eax, SYS_READ
    mov rdi, [rel in_fd]
    lea rsi, [rel in_buf]
    mov edx, BUFFER_SIZE
    syscall
    cmp rax, 0
    jle .close_all

    mov rcx, rax                        ; remaining bytes
    lea rsi, [rel in_buf]
    lea rdi, [rel out_buf]
    xor r8, r8                          ; output byte counter

.avx2_loop:
    cmp rcx, 24                         ; At least 24 input bytes remaining?
    jl .scalar_triplet_loop             ; Handle < 24 bytes with scalar tail loop

    ; Load 12 bytes into low 128-bit lane, 12 bytes into high 128-bit lane
    vmovdqu xmm0, [rsi]                 ; Low 128-bit lane = bytes [0..15] (uses 0..11)
    vinserti128 ymm0, ymm0, [rsi + 12], 1 ; High 128-bit lane = bytes [12..27] (uses 12..23)

    ; Permute [b0, b1, b2] -> [b1, b0, b2, b1] per 32-bit dword
    vpshufb ymm0, ymm0, ymm8            ; Parallel in-lane byte shuffle (32 bytes)

    ; Extract 4 x 6-bit indices per dword
    vpand    ymm1, ymm0, ymm9           ; Isolate bits for c0 and c2
    vpmulhuw ymm1, ymm1, ymm10          ; Unsigned high-word multiply shifts c0/c2 into byte position
    vpand    ymm2, ymm0, ymm11          ; Isolate bits for c1 and c3
    vpmullw  ymm2, ymm2, ymm12          ; Low-word multiply shifts c1/c3 into byte position
    vpor     ymm0, ymm1, ymm2           ; YMM0 = 32 packed 6-bit indices [0..63]

    ; Branchless 6-bit index -> Base64 ASCII mapping
    vpsubusb ymm1, ymm0, ymm13          ; Unsigned saturating sub: max(idx - 51, 0)
    vpcmpgtb ymm2, ymm14, ymm0          ; Signed byte compare: (26 > idx) ? 0xFF : 0x00
    vpand    ymm2, ymm2, [rel vec_13]   ; 13 if idx in [0..25] ('A'..'Z'), else 0
    vpaddb   ymm1, ymm1, ymm2           ; YMM1 = LUT index (0..13)
    vpshufb  ymm1, ymm15, ymm1          ; Parallel 16-entry LUT lookup for ASCII delta
    vpaddb   ymm0, ymm0, ymm1           ; YMM0 = 32 valid Base64 ASCII bytes

    vmovdqu [rdi], ymm0                 ; Unaligned 32-byte store to out_buf
    add rsi, 24                         ; Advance input ptr by 24 bytes
    add rdi, 32                         ; Advance output ptr by 32 bytes
    add r8, 32                          ; output_len += 32
    sub rcx, 24                         ; remaining -= 24
    jmp .avx2_loop

.scalar_triplet_loop:
    cmp rcx, 3
    jl .handle_tail

    movzx eax, byte [rsi]
    movzx ebx, byte [rsi + 1]
    movzx edx, byte [rsi + 2]
    lea r12, [rel b64_table]

    mov r9d, eax
    shr r9d, 2
    mov r10b, [r12 + r9]
    mov [rdi], r10b

    mov r9d, eax
    and r9d, 3
    shl r9d, 4
    mov r11d, ebx
    shr r11d, 4
    or  r9d, r11d
    mov r10b, [r12 + r9]
    mov [rdi + 1], r10b

    mov r9d, ebx
    and r9d, 15
    shl r9d, 2
    mov r11d, edx
    shr r11d, 6
    or  r9d, r11d
    mov r10b, [r12 + r9]
    mov [rdi + 2], r10b

    and edx, 0x3F
    mov r10b, [r12 + rdx]
    mov [rdi + 3], r10b

    add rsi, 3
    add rdi, 4
    add r8, 4
    sub rcx, 3
    jmp .scalar_triplet_loop

.handle_tail:
    cmp rcx, 0
    je .flush_buffer
    lea r12, [rel b64_table]

    cmp rcx, 1
    je .tail_one

    ; 2 bytes left -> 3 chars + '='
    movzx eax, byte [rsi]
    movzx ebx, byte [rsi + 1]
    mov r9d, eax
    shr r9d, 2
    mov r10b, [r12 + r9]
    mov [rdi], r10b

    mov r9d, eax
    and r9d, 3
    shl r9d, 4
    mov r11d, ebx
    shr r11d, 4
    or  r9d, r11d
    mov r10b, [r12 + r9]
    mov [rdi + 1], r10b

    mov r9d, ebx
    and r9d, 15
    shl r9d, 2
    mov r10b, [r12 + r9]
    mov [rdi + 2], r10b
    mov byte [rdi + 3], '='
    add r8, 4
    jmp .flush_buffer

.tail_one:
    movzx eax, byte [rsi]
    mov r9d, eax
    shr r9d, 2
    mov r10b, [r12 + r9]
    mov [rdi], r10b

    mov r9d, eax
    and r9d, 3
    shl r9d, 4
    mov r10b, [r12 + r9]
    mov [rdi + 1], r10b
    mov byte [rdi + 2], '='
    mov byte [rdi + 3], '='
    add r8, 4

.flush_buffer:
    mov eax, SYS_WRITE
    mov rdi, [rel out_fd]
    lea rsi, [rel out_buf]
    mov rdx, r8
    syscall
    jmp .stream_loop

.close_all:
    vzeroupper
    mov eax, SYS_CLOSE
    mov rdi, [rel in_fd]
    syscall
    mov eax, SYS_CLOSE
    mov rdi, [rel out_fd]
    syscall

    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0

.err_input:
    WRITE_FD STDERR, err_open, len_open
.fatal:
    EXIT_CODE 1
