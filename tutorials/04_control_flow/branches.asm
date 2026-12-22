; ==============================================================================
; Program: branches.asm
; Description: Implementation of an if-else ladder in x86-64 assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — RFLAGS-Driven Conditional Branching (Macro-Op Fusion):
;
;   mov rax, [test_val]  -->  RAX = -25 (0xFFFFFFFFFFFFFFE7)
;          |
;          v  cmp rax, 0     (computes RAX - 0, discards result, updates RFLAGS)
;   RFLAGS: SF=1, ZF=0, OF=0
;          |
;          +---> jl .is_negative   (checks SF != OF -> 1 != 0 -> TAKEN!)
;          |       |  (Macro-op fused with cmp on modern x86-64 uArchs!)
;          |       v
;          |     .is_negative: RSI = &msg_neg, RDX = 19, jmp .print
;          |
;          +---> jg .is_positive   (skipped)
;          +---> .is_zero          (skipped)
;          |
;          v
;   .print: sys_write(1, RSI, RDX) -> Ring-3 -> Ring-0 -> prints "Number is negative\n"
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <stdint.h>
;
; static int64_t test_val = -25;
;
; int main(void) {
;     const char *msg;
;     size_t len;
;
;     if (test_val < 0) {
;         msg = "Number is negative\n";
;         len = 19;
;     } else if (test_val > 0) {
;         msg = "Number is positive\n";
;         len = 19;
;     } else {
;         msg = "Number is zero\n";
;         len = 15;
;     }
;
;     write(STDOUT_FILENO, msg, len);
;     _exit(0);
; }
; ==============================================================================

section .data
    msg_pos:  db "Number is positive", 10
    len_pos:  equ $ - msg_pos

    msg_neg:  db "Number is negative", 10
    len_neg:  equ $ - msg_neg

    msg_zero: db "Number is zero", 10
    len_zero: equ $ - msg_zero

    test_val: dq -25

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; If-Else Ladder:
    ; C equivalent:
    ;   if (test_val < 0) goto is_negative;
    ;   else if (test_val > 0) goto is_positive;
    ;   else goto is_zero;
    ; --------------------------------------------------------------------------
    mov rax, [test_val]     ; Load 64-bit signed int (-25) from .data -> RAX

    ; Compare rax with 0 (sets RFLAGS: ZF, SF, OF; macro-op fuses with jl)
    cmp rax, 0              ; Virtual subtraction (RAX - 0): sets SF=1, ZF=0, OF=0
    jl  .is_negative        ; Signed < 0: jump if SF != OF (TAKEN for -25)
    jg  .is_positive        ; Signed > 0: jump if ZF == 0 and SF == OF
    ; Fall-through if (rax == 0) (ZF == 1)

.is_zero:
    ; C equivalent: msg = msg_zero; len = len_zero;
    mov rsi, msg_zero       ; RSI = &msg_zero (2nd syscall arg: buffer pointer)
    mov rdx, len_zero       ; RDX = 15 (3rd syscall arg: byte count)
    jmp .print              ; Unconditional jump (sets RIP directly, bypasses other cases)

.is_positive:
    ; C equivalent: msg = msg_pos; len = len_pos;
    mov rsi, msg_pos        ; RSI = &msg_pos (2nd syscall arg)
    mov rdx, len_pos        ; RDX = 19 (3rd syscall arg)
    jmp .print              ; Unconditional jump to shared syscall epilogue

.is_negative:
    ; C equivalent: msg = msg_neg; len = len_neg;
    mov rsi, msg_neg        ; RSI = &msg_neg (2nd syscall arg)
    mov rdx, len_neg        ; RDX = 19 (3rd syscall arg)
    jmp .print              ; Unconditional jump to .print

.print:
    ; --------------------------------------------------------------------------
    ; C equivalent: write(1, msg, len);
    ; --------------------------------------------------------------------------
    mov rax, 1              ; RAX = SYS_write (1)
    mov rdi, 1              ; RDI = STDOUT_FILENO (1)
    syscall                 ; Ring-3 -> Ring-0 trap: kernel writes RDX bytes from RSI

    ; --------------------------------------------------------------------------
    ; C equivalent: _exit(0);
    ; --------------------------------------------------------------------------
    mov rax, 60             ; RAX = SYS_exit (60)
    xor rdi, rdi            ; RDI = 0 (dependency-breaking zero idiom, ZF=1)
    syscall                 ; Ring-3 -> Ring-0 trap: _exit(0)
