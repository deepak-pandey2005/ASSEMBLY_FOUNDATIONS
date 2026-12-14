; ==============================================================================
; projects/24_lz77_compressor/lz77_opt.asm
; Lossless LZ77 Sliding-Window Compressor & Decompressor in Pure x86-64
; Token format (4 bytes): [offset_u8 | match_len_u8 | next_lit_u8 | flags_u8]
; Compresses repetitive payload, decompresses, and verifies bit-exact via AVX2!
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
    tok_buf: resb 512                   ; compressed tokens
    alignb 32
    dec_out: resb 128                   ; decompressed output

section .text
global _start
_start:
    ; 1. LZ77 Compress raw_in[0..63] -> tok_buf
    lea rsi, [rel raw_in]
    lea rdi, [rel tok_buf]
    xor r12, r12                        ; pos = 0

.comp_lp:
    cmp r12, raw_len
    jge .comp_done

    xor r8d, r8d                        ; best_off = 0
    xor r9d, r9d                        ; best_len = 0

    ; Search sliding window [max(0, pos-64)..pos-1]
    xor r10, r10
    cmp r12, 64
    jle .win_lp
    lea r10, [r12 - 64]
.win_lp:
    cmp r10, r12
    jge .emit_tok
    lea rbx, [rsi + r10]
    xor ecx, ecx
.match_lp:
    lea rax, [r12 + rcx]
    cmp rax, raw_len - 1                ; leave 1 byte for next_lit
    jge .chk_best
    mov dl, [rbx + rcx]
    cmp dl, [rsi + rax]
    jne .chk_best
    inc ecx
    cmp ecx, 250
    jl .match_lp
.chk_best:
    cmp ecx, r9d
    jle .nx_win
    mov r9d, ecx
    mov rax, r12
    sub rax, r10
    mov r8d, eax                        ; best_off
.nx_win:
    inc r10
    jmp .win_lp

.emit_tok:
    mov [rdi + 0], r8b                  ; offset
    mov [rdi + 1], r9b                  ; match_len
    lea rax, [r12 + r9]
    mov dl, [rsi + rax]
    mov [rdi + 2], dl                   ; next_lit
    mov byte [rdi + 3], 1
    add rdi, 4
    add r12, r9
    inc r12
    jmp .comp_lp

.comp_done:
    mov byte [rdi + 3], 0               ; EOF token

    ; 2. LZ77 Decompress tok_buf -> dec_out
    lea rsi, [rel tok_buf]
    lea rdi, [rel dec_out]
.dec_lp:
    cmp byte [rsi + 3], 0
    je .verify
    movzx r8d, byte [rsi + 0]           ; offset
    movzx r9d, byte [rsi + 1]           ; len
    movzx edx, byte [rsi + 2]           ; next_lit
    test r9d, r9d
    jz .put_lit
    mov rbx, rdi
    sub rbx, r8
    xor ecx, ecx
.cp_m:
    mov al, [rbx + rcx]
    mov [rdi + rcx], al
    inc ecx
    cmp ecx, r9d
    jl .cp_m
    add rdi, r9
.put_lit:
    mov [rdi], dl
    inc rdi
    add rsi, 4
    jmp .dec_lp

.verify:
    ; Verify 64-byte dec_out == raw_in in 2 AVX2 vpcmpeqb comparisons!
    vmovdqa ymm0, [rel dec_out]
    vmovdqa ymm1, [rel dec_out + 32]
    vpcmpeqb ymm0, ymm0, [rel raw_in]
    vpcmpeqb ymm1, ymm1, [rel raw_in + 32]
    vpmovmskb eax, ymm0
    vpmovmskb edx, ymm1
    vzeroupper
    cmp eax, -1
    jne .fail
    cmp edx, -1
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
