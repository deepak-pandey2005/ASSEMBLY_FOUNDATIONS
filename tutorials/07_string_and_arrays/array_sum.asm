; ==============================================================================
; Program: array_sum.asm
; Description: Demonstrates rep movsb (block memory copy) and array transformations
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — ERMSB (rep movsb) & Zero-Extending Byte Load (movzx):
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. Block Copy (cld + rep movsb):                                        │
;   │      DF=0, RSI=&src_data, RDI=&dest_data, RCX=8                         │
;   │      src_data:  [ 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 ]               │
;   │                    │    │    │    │    │    │    │    │ (ERMSB ucode)   │
;   │                    ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼                 │
;   │      dest_data: [ 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 ] RCX->0, +8B   │
;   │                                                                         │
;   │ 2. Zero-Extended Byte Sum (.sum_loop):                                  │
;   │      movzx rbx, byte [dest_data + rsi]                                  │
;   │        byte (8b) ──> RBX = [ 0x00000000000000 | byte ] (upper cleared!) │
;   │      add rax, rbx ──> RAX = 360 ──> mov [accum], rax                    │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <string.h>
; #include <stdint.h>
; #include <unistd.h>
;
; static const uint8_t src_data[8] = {10, 20, 30, 40, 50, 60, 70, 80};
; static uint8_t       dest_data[8];
; static uint64_t      accum;
;
; int main(void) {
;     // 1. Fast block copy using memcpy (REP MOVSB)
;     memcpy(dest_data, src_data, sizeof(src_data));
;
;     // 2. Sum elements of the copied array
;     uint64_t sum = 0;
;     for (size_t i = 0; i < sizeof(src_data); i++) {
;         sum += (uint64_t)dest_data[i];
;     }
;     accum = sum; // 10+20+30+40+50+60+70+80 = 360
;
;     _exit(0);
; }
; ==============================================================================

section .data
    ; C equivalent: static const uint8_t src_data[8] = {10, 20, 30, 40, 50, 60, 70, 80};
    src_data: db 10, 20, 30, 40, 50, 60, 70, 80
    src_len:  equ $ - src_data

section .bss
    ; C equivalent: static uint8_t dest_data[8];
    dest_data: resb 8
    ; C equivalent: static uint64_t accum;
    accum:     resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Fast block copy using REP MOVSB
    ; C equivalent: memcpy(dest_data, src_data, 8);
    ; --------------------------------------------------------------------------
    cld                         ; Clear RFLAGS.DF = 0 (auto-increment RSI/RDI in string ops)
    lea rsi, [src_data]         ; RSI = &src_data[0] (AGU only, no mem read)
    lea rdi, [dest_data]        ; RDI = &dest_data[0] (AGU only)
    mov rcx, src_len            ; RCX = 8 (byte count for REP prefix)
    rep movsb                   ; Hardware/ERMSB block copy: while (RCX--) *RDI++ = *RSI++

    ; --------------------------------------------------------------------------
    ; 2. Sum elements of the copied array
    ; C equivalent:
    ;   uint64_t sum = 0;
    ;   for (size_t rsi = 0; rsi < src_len; rsi++) { sum += dest_data[rsi]; }
    ;   accum = sum;
    ; --------------------------------------------------------------------------
    xor rax, rax                ; RAX = 0 (64-bit accumulator; dependency-breaking idiom)
    xor rsi, rsi                ; RSI = 0 (64-bit byte index i = 0)

.sum_loop:
    cmp rsi, src_len            ; Compare index RSI with 8 (macro-op fuses with jge)
    jge .done_sum               ; Exit loop when RSI >= 8 (SF == OF)
    movzx rbx, byte [dest_data + rsi] ; Load 8-bit element, zero-extend bits [63:8] -> RBX
    add rax, rbx                ; RAX += RBX (accumulates 10+20+...+80 = 360)
    inc rsi                     ; RSI++ (advance to next byte)
    jmp .sum_loop               ; Back-edge jump to loop header

.done_sum:
    mov [accum], rax            ; Store 360 -> .bss[accum]

    ; Clean exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
