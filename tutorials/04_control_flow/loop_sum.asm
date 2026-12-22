; ==============================================================================
; Program: loop_sum.asm
; Description: Compute sum of 1..N and iterate through an integer array
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Loop Pipeline, Branch Prediction & SIB Array Walk:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ Loop 1 (.for_loop: sum 1..10):                                          │
;   │   RAX=0, RCX=1 ──> [cmp rcx, 10 + jg .loop_end] (macro-op fused!)       │
;   │                      ├─ RCX <= 10: add rax, rcx; inc rcx; jmp .for_loop │
;   │                      └─ RCX == 11: branch -> .loop_end (RAX = 55)       │
;   │                                                                         │
;   │ Loop 2 (.array_loop: SIB walk over array[0..4]):                        │
;   │   R8=0, RSI=0  ──> [cmp rsi, 5 + jge .done_array] (macro-op fused!)     │
;   │                      ├─ RSI < 5: add r8, [array + rsi*8] (AGU + L1d)    │
;   │                      │           inc rsi; jmp .array_loop               │
;   │                      └─ RSI == 5: R8 = 150 -> mov [total], r8           │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; static int64_t array[5] = {10, 20, 30, 40, 50};
; static int64_t total;
;
; int main(void) {
;     // 1. Calculate sum of 1 to 10
;     int64_t sum1 = 0;
;     for (int64_t i = 1; i <= 10; i++) {
;         sum1 += i;
;     }
;     // sum1 is now 55 (1+2+3+4+5+6+7+8+9+10)
;
;     // 2. Iterate through array and sum elements
;     int64_t sum2 = 0;
;     for (size_t rsi = 0; rsi < 5; rsi++) {
;         sum2 += array[rsi];
;     }
;     total = sum2; // 150
;
;     _exit(0);
; }
; ==============================================================================

section .data
    array: dq 10, 20, 30, 40, 50
    array_len: equ 5

section .bss
    total: resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Calculate sum of 1 to 10
    ; C equivalent:
    ;   int64_t sum = 0;
    ;   for (int64_t i = 1; i <= 10; i++) { sum += i; }
    ; --------------------------------------------------------------------------
    xor rax, rax            ; RAX = 0 (accumulator; zeroing idiom breaks false dep)
    mov rcx, 1              ; RCX = 1 (loop counter i = 1)

.for_loop:
    cmp rcx, 10             ; Virtual sub (RCX - 10): sets ZF/SF/OF/CF (fuses with jg)
    jg .loop_end            ; Exit loop if signed RCX > 10 (ZF=0 & SF=OF)
    add rax, rcx            ; RAX += RCX (accumulates 1+2+...+10)
    inc rcx                 ; RCX++ (updates ZF/SF/OF, preserves CF)
    jmp .for_loop           ; Unconditional back-edge to loop header

.loop_end:
    ; RAX is now 55 (1+2+3+4+5+6+7+8+9+10)

    ; --------------------------------------------------------------------------
    ; 2. Iterate through array and sum elements
    ; C equivalent:
    ;   int64_t total_sum = 0;
    ;   for (size_t i = 0; i < array_len; i++) { total_sum += array[i]; }
    ;   total = total_sum;
    ; --------------------------------------------------------------------------
    xor r8, r8              ; R8 = 0 (64-bit accumulator; REX.B prefix)
    xor rsi, rsi            ; RSI = 0 (64-bit array index i = 0)

.array_loop:
    cmp rsi, array_len      ; Compare index RSI with 5 (macro-op fuses with jge)
    jge .done_array         ; Exit loop if signed RSI >= 5 (SF == OF)

    add r8, [array + rsi*8] ; SIB load-op: R8 += *(uint64_t*)(array + RSI*8)
    inc rsi                 ; RSI++ (advance to next 8-byte element)
    jmp .array_loop         ; Back-edge jump (BTB predicts taken for iter 0..4)

.done_array:
    mov [total], r8         ; Store 150 -> .bss[total]

    ; Exit with status 0
    ; C equivalent: _exit(0);
    mov rax, 60             ; RAX = SYS_exit (60)
    xor rdi, rdi            ; RDI = 0 (status = 0)
    syscall                 ; Ring-3 -> Ring-0 trap: _exit(0)
