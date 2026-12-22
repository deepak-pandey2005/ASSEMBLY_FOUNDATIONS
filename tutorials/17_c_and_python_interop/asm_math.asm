; ==============================================================================
; Program: asm_math.asm
; Description: Native math kernel exportable to C and Python via System V ABI
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Declarations & Implementations:
; ------------------------------------------------------------------------------
; #include <stdint.h>
;
; int64_t fast_multiply_add(int64_t a, int64_t b, int64_t c) {
;     return (a * b) + c;
; }
;
; int64_t fast_factorial(int64_t n) {
;     int64_t result = 1;
;     while (n > 1) {
;         result *= n;
;         n--;
;     }
;     return result;
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (System V AMD64 ABI Leaf-Function Execution):
; ------------------------------------------------------------------------------
;   Caller (C / Python ctypes)            Callee (asm_math.asm - Leaf Functions)
;   +--------------------------+          +------------------------------------+
;   | RDI = arg1 (a or n)      |  CALL    | No stack frame needed (leaf func)! |
;   | RSI = arg2 (b)           | -------> | Return addr sits at [RSP]          |
;   | RDX = arg3 (c)           |          | RDI, RSI, RDX, RAX are caller-saved|
;   +--------------------------+          +------------------------------------+
;                                                        |
;   [1] fast_multiply_add(a, b, c):                      v
;       RDI(a) ---> [ mov rax, rdi ] ---> [ imul rax, rsi ] ---> [ add rax, rdx ]
;                                              |                       |
;                                         RAX = a * b             RAX = (a*b)+c
;                                                                      |
;                                                                     RET -> RAX
;
;   [2] fast_factorial(n):
;       RAX = 1; cmp rdi, 1 --(<=1)--> .done (ret RAX)
;                    | (>1)
;                    v
;       +-----> [ imul rax, rdi ] -> [ dec rdi ] -> [ cmp rdi, 1 ]
;       |                                                  |
;       +---------------- jg .loop (macro-op fused) -------+
;                                    | (<=1)
;                                    v
;                                  .done -> RET (result in RAX)
; ==============================================================================

section .text
global fast_multiply_add
global fast_factorial

; ------------------------------------------------------------------------------
; int64_t fast_multiply_add(int64_t a, int64_t b, int64_t c)
; Computes: (a * b) + c
;
; System V AMD64 Calling Convention:
;   RDI = 1st arg: int64_t a
;   RSI = 2nd arg: int64_t b
;   RDX = 3rd arg: int64_t c
; Returns 64-bit signed integer in RAX (caller-saved; no callee-saved regs touched)
; ------------------------------------------------------------------------------
fast_multiply_add:
    mov rax, rdi        ; RAX = a (64-bit register-to-register move; handled by reg renamer)
    imul rax, rsi       ; RAX = signed 64-bit (RAX * RSI); updates CF/OF if product overflows 64 bits
    add rax, rdx        ; RAX = (a * b) + c; updates CF, PF, AF, ZF, SF, OF
    ret                 ; Pop 64-bit return address from [RSP] into RIP; RAX holds return value

; ------------------------------------------------------------------------------
; int64_t fast_factorial(int64_t n)
; Computes n! iteratively (valid for n <= 20 without 64-bit signed overflow)
;
; System V AMD64 Calling Convention:
;   RDI = 1st arg: int64_t n (caller-saved, safe to decrement in-place)
; Returns in RAX
; ------------------------------------------------------------------------------
fast_factorial:
    mov rax, 1          ; RAX = 1 (accumulator; 32-bit mov eax,1 would also zero-extend, here 64-bit)
    cmp rdi, 1          ; Compute (RDI - 1) and set RFLAGS (ZF, SF, OF) without modifying RDI
    jle .done           ; Macro-op fused with cmp: branch if (ZF==1 || SF!=OF), i.e., n <= 1

.loop:
    imul rax, rdi       ; RAX *= RDI (3-cycle latency on modern x86; loop-carried dependency on RAX)
    dec rdi             ; RDI -= 1 (updates ZF/SF/OF/AF/PF, preserves CF)
    cmp rdi, 1          ; Compare remaining counter against 1
    jg .loop            ; Macro-op fused with cmp: loop while (ZF==0 && SF==OF), i.e., n > 1

.done:
    ret                 ; Pop return RIP from [RSP] and return RAX to C/Python caller
