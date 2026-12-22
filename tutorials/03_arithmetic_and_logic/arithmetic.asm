; ==============================================================================
; Program: arithmetic.asm
; Description: Addition, subtraction, multi-word carry, multiplication and division
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — ALU, RDX:RAX Divider & Multi-Precision Carry Chain:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. ADD / SUB:  RAX(100) +/- [val2](30) -> RAX(130 / 70), updates FLAGS  │
;   │ 2. IMUL:       RAX(100) *   [val2](30) -> RAX(3000), 2-op signed mul    │
;   │ 3. CQO + IDIV:                                                          │
;   │      RAX (64b signed) ──[CQO sign-extends bit 63]──> RDX:RAX (128b)     │
;   │      RDX:RAX (0:100) / RBX (30) ══[IDIV]══> RAX=3 (quot), RDX=10 (rem)  │
;   │ 4. 128-bit Carry (ADD + ADC):                                           │
;   │      Lower 64b: RAX(0xFFFF..FF) + 1  ──> RAX = 0, RFLAGS.CF = 1         │
;   │      Upper 64b: RBX(10) + 0 + CF(1)  ──> RBX = 11 (ADC propagates CF!)  │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; static int64_t val1 = 100;
; static int64_t val2 = 30;
;
; static int64_t sum;
; static int64_t diff;
; static int64_t product;
; static int64_t quotient;
; static int64_t remainder;
;
; int main(void) {
;     // 1. Basic Addition & Subtraction
;     sum  = val1 + val2;             // 100 + 30 = 130
;     diff = val1 - val2;             // 100 - 30 = 70
;
;     // 2. Multiplication
;     product = val1 * val2;          // 100 * 30 = 3000
;
;     // 3. Division & Remainder
;     quotient  = val1 / val2;        // 100 / 30 = 3
;     remainder = val1 % val2;        // 100 % 30 = 10
;
;     // 4. 128-bit Addition with Carry (__int128 in GCC/Clang)
;     unsigned __int128 big_a = 0xFFFFFFFFFFFFFFFFULL;
;     unsigned __int128 big_b = 1;
;     unsigned __int128 big_sum = big_a + big_b; // lower 64-bit = 0, upper 64-bit carry = 1
;
;     _exit(0);
; }
; ==============================================================================

section .data
    ; C equivalent: static int64_t val1 = 100;
    val1: dq 100
    ; C equivalent: static int64_t val2 = 30;
    val2: dq 30

section .bss
    ; C equivalent: static int64_t sum, diff, product, quotient, remainder;
    sum:       resq 1
    diff:      resq 1
    product:   resq 1
    quotient:  resq 1
    remainder: resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Basic Addition & Subtraction
    ; C equivalent: sum = val1 + val2; diff = val1 - val2;
    ; --------------------------------------------------------------------------
    mov rax, [val1]             ; L1d load: RAX = val1 (100); RFLAGS unchanged
    add rax, [val2]             ; RAX = 100 + 30 = 130; updates CF/OF/SF/ZF/AF/PF
    mov [sum], rax              ; Store 64-bit result RAX -> .bss[sum]

    mov rax, [val1]             ; L1d load: RAX = val1 (100)
    sub rax, [val2]             ; RAX = 100 - 30 = 70; updates CF(borrow)/OF/SF/ZF/AF/PF
    mov [diff], rax             ; Store 64-bit result RAX -> .bss[diff]

    ; --------------------------------------------------------------------------
    ; 2. Multiplication (IMUL - signed)
    ; C equivalent: product = val1 * val2;
    ; --------------------------------------------------------------------------
    mov rax, [val1]             ; RAX = 100
    imul rax, [val2]            ; Signed 64x64->64 mul: RAX = 3000; sets CF=OF=0 (fits in 64b)
    mov [product], rax          ; Store 64-bit product -> .bss[product]

    ; --------------------------------------------------------------------------
    ; 3. Division (IDIV - signed 64-bit)
    ; C equivalent: quotient = val1 / val2; remainder = val1 % val2;
    ; --------------------------------------------------------------------------
    mov rax, [val1]             ; RAX = 100 (low 64 bits of 128-bit signed dividend)
    cqo                         ; Sign-extend RAX[63] into all 64 bits of RDX (RDX = 0)
    mov rbx, [val2]             ; RBX = 30  (64-bit signed divisor)
    idiv rbx                    ; Hardware divider: RDX:RAX / RBX -> RAX=3 (quot), RDX=10 (rem)
                                ; (Note: IDIV leaves arithmetic flags undefined)

    mov [quotient], rax         ; Store quotient (3) -> .bss[quotient]
    mov [remainder], rdx        ; Store remainder (10) -> .bss[remainder]

    ; --------------------------------------------------------------------------
    ; 4. Multi-precision Addition with Carry (ADC)
    ; C equivalent: unsigned __int128 lower carry into upper word
    ; --------------------------------------------------------------------------
    mov rax, 0xFFFFFFFFFFFFFFFF ; Max 64-bit unsigned integer (UINT64_MAX)
    add rax, 1                  ; RAX wraps to 0; sets RFLAGS.CF = 1, ZF = 1
    mov rbx, 10                 ; Upper 64-bit limb = 10 (MOV does not modify RFLAGS.CF!)
    adc rbx, 0                  ; RBX = RBX + 0 + CF = 10 + 0 + 1 = 11 (consumes CF)

    ; Clean exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (zeroing idiom: clears RDI, ZF=1)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
