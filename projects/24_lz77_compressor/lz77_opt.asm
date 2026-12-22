; ==============================================================================
; projects/24_lz77_compressor/lz77_opt.asm
; Lossless LZ77 Sliding-Window Compressor & Decompressor in Pure x86-64
; Token format (4 bytes): [offset_u8 | match_len_u8 | next_lit_u8 | flags_u8]
; Compresses repetitive payload, decompresses, and verifies bit-exact via AVX2!
;
; CPU Execution & AVX2 Verification Pipeline:
;   +-----------------------------------------------------------------------+
;   | 1. Compressor (.comp_lp):                                             |
;   |    RSI = &raw_in[0..63], R12 = pos, RDI = &tok_buf                    |
;   |    Window [max(0, pos-64)..pos-1] via R10 -> longest match (R8, R9)   |
;   |    Emit 4B token: [off_u8 | len_u8 | next_lit_u8 | flags=1]           |
;   |    On EOF: flags=0 sentinel at [RDI+3]                                |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 2. Decompressor (.dec_lp):                                            |
;   |    RSI = &tok_buf, RDI = &dec_out                                     |
;   |    If len > 0: copy byte-by-byte from [RDI - off] (supports RLE!)     |
;   |    Append next_lit -> RDI++, RSI += 4                                 |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 3. AVX2 256-bit SIMD Bit-Exact Verification (.verify):                |
;   |    YMM0 = dec_out[0..31]  --vpcmpeqb--> raw_in[0..31]  -> mask EAX=-1 |
;   |    YMM1 = dec_out[32..63] --vpcmpeqb--> raw_in[32..63] -> mask EDX=-1 |
;   |    vzeroupper (clears YMM upper 128b to avoid AVX-SSE transition stall)|
;   +-----------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 32
    raw_in:  db "ABCDABCDABCDABCD_ASSEMBLY_ASSEMBLY_FOUNDATIONS_1234123412341234!", 0
    raw_len  equ $ - raw_in - 1         ; 64 bytes
    msg_ok:  db "[+] [OPT AVX2 LZ77] Compressed & decompressed 64B -> bit-exact match!", 10
    len_ok:  equ $ - msg_ok

section .bss
    alignb 32
    tok_buf: resb 512                   ; compressed tokens (32B aligned)
    alignb 32
    dec_out: resb 128                   ; decompressed output (32B aligned for vmovdqa)

section .text
global _start
_start:
    ; 1. LZ77 Compress raw_in[0..63] -> tok_buf
    lea rsi, [rel raw_in]               ; RSI = base pointer to 64-byte input buffer
    lea rdi, [rel tok_buf]              ; RDI = write cursor in compressed token buffer
    xor r12, r12                        ; pos = 0 (current input index)

.comp_lp:
    cmp r12, raw_len                    ; Reached end of 64-byte input?
    jge .comp_done

    xor r8d, r8d                        ; best_off = 0 (zero-extends R8)
    xor r9d, r9d                        ; best_len = 0 (zero-extends R9)

    ; Search sliding window [max(0, pos-64)..pos-1]
    xor r10, r10                        ; R10 = window_start = 0
    cmp r12, 64                         ; Is pos > 64?
    jle .win_lp
    lea r10, [r12 - 64]                 ; Clamp window_start = pos - 64 via AGU
.win_lp:
    cmp r10, r12                        ; Scanned all candidate positions < pos?
    jge .emit_tok
    lea rbx, [rsi + r10]                ; RBX = &raw_in[window_cursor]
    xor ecx, ecx                        ; ECX = match_len = 0
.match_lp:
    lea rax, [r12 + rcx]                ; RAX = pos + match_len
    cmp rax, raw_len - 1                ; leave 1 byte for next_lit
    jge .chk_best
    mov dl, [rbx + rcx]                 ; DL = window byte at raw_in[window_cursor + match_len]
    cmp dl, [rsi + rax]                 ; Compare against lookahead byte raw_in[pos + match_len]
    jne .chk_best                       ; Mismatch ends current match extension
    inc ecx                             ; match_len++
    cmp ecx, 250                        ; Cap match_len at 250 (fits in u8)
    jl .match_lp
.chk_best:
    cmp ecx, r9d                        ; Is match_len > best_len?
    jle .nx_win
    mov r9d, ecx                        ; best_len = match_len
    mov rax, r12                        ; RAX = pos
    sub rax, r10                        ; RAX = pos - window_cursor (back-reference offset)
    mov r8d, eax                        ; best_off = offset (zero-extends R8)
.nx_win:
    inc r10                             ; Advance window_cursor++
    jmp .win_lp

.emit_tok:
    mov [rdi + 0], r8b                  ; offset (1 byte)
    mov [rdi + 1], r9b                  ; match_len (1 byte)
    lea rax, [r12 + r9]                 ; RAX = pos + best_len
    mov dl, [rsi + rax]                 ; Load literal byte following the match
    mov [rdi + 2], dl                   ; next_lit (1 byte)
    mov byte [rdi + 3], 1               ; flags = 1 (valid token)
    add rdi, 4                          ; Advance token write cursor by 4 bytes
    add r12, r9                         ; pos += best_len
    inc r12                             ; pos += 1 (account for next_lit)
    jmp .comp_lp

.comp_done:
    mov byte [rdi + 3], 0               ; EOF token (flags = 0 sentinel)

    ; 2. LZ77 Decompress tok_buf -> dec_out
    lea rsi, [rel tok_buf]              ; RSI = token read cursor
    lea rdi, [rel dec_out]              ; RDI = decompressed output write cursor
.dec_lp:
    cmp byte [rsi + 3], 0               ; Check flags == 0 (EOF sentinel)?
    je .verify
    movzx r8d, byte [rsi + 0]           ; offset (zero-extended 8->32->64 bits)
    movzx r9d, byte [rsi + 1]           ; len (zero-extended 8->32->64 bits)
    movzx edx, byte [rsi + 2]           ; next_lit (zero-extended)
    test r9d, r9d                       ; Is match_len == 0 (pure literal)?
    jz .put_lit
    mov rbx, rdi                        ; RBX = current output cursor
    sub rbx, r8                         ; RBX = back-reference source (dec_out_cur - offset)
    xor ecx, ecx                        ; ECX = copy index i = 0
.cp_m:
    mov al, [rbx + rcx]                 ; Byte-by-byte copy (handles overlapping RLE matches!)
    mov [rdi + rcx], al                 ; Write byte to dec_out
    inc ecx                             ; i++
    cmp ecx, r9d                        ; Copied all match_len bytes?
    jl .cp_m
    add rdi, r9                         ; Advance output cursor by match_len
.put_lit:
    mov [rdi], dl                       ; Append next_lit byte
    inc rdi                             ; Advance output cursor by 1
    add rsi, 4                          ; Advance token cursor to next 4-byte token
    jmp .dec_lp

.verify:
    ; Verify 64-byte dec_out == raw_in in 2 AVX2 vpcmpeqb comparisons!
    vmovdqa ymm0, [rel dec_out]         ; Aligned 256-bit load: dec_out[0..31] -> YMM0
    vmovdqa ymm1, [rel dec_out + 32]    ; Aligned 256-bit load: dec_out[32..63] -> YMM1
    vpcmpeqb ymm0, ymm0, [rel raw_in]   ; 32x parallel byte compare: 0xFF if equal, 0x00 if not
    vpcmpeqb ymm1, ymm1, [rel raw_in + 32] ; Compare upper 32 bytes against raw_in[32..63]
    vpmovmskb eax, ymm0                 ; Extract MSB of each of 32 bytes into 32-bit mask EAX
    vpmovmskb edx, ymm1                 ; Extract MSB of each of 32 bytes into 32-bit mask EDX
    vzeroupper                          ; Zero upper 128 bits of YMM0-15 (clean AVX->SSE state)
    cmp eax, -1                         ; 0xFFFFFFFF (-1) means all 32 lower bytes matched
    jne .fail
    cmp edx, -1                         ; 0xFFFFFFFF (-1) means all 32 upper bytes matched
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
