; ==============================================================================
; Program: function_call.asm
; Description: Demonstrates writing functions following System V AMD64 ABI
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — CALL/RET Stack & System V AMD64 Register Flow:
;
;   _start: RDI=10, RSI=20, RDX=30
;          |
;          v  call add_three_numbers  (RSP -= 8; [RSP] = return RIP; RIP = target)
;   +-----------------------------------------------------------------------+
;   | Stack:  [RSP] -> [ return RIP in _start ]                             |
;   | ALU:    RAX = RDI(10) + RSI(20) + RDX(30) = 60                        |
;   +-----------------------------------------------------------------------+
;          |
;          v  ret                     (RIP = [RSP]; RSP += 8; RAS predicts!)
;   _start: RDI <-- RAX (60)
;          |
;          v  call square             (pushes new return RIP onto stack)
;   +-----------------------------------------------------------------------+
;   | ALU:    RAX = RDI(60) * RDI(60) = 3600                                |
;   +-----------------------------------------------------------------------+
;          |
;          v  ret  -->  _start: sys_exit(0)
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; int64_t add_three_numbers(int64_t a, int64_t b, int64_t c) {
;     return a + b + c;
; }
;
; int64_t square(int64_t x) {
;     return x * x;
; }
;
; int main(void) {
;     int64_t sum = add_three_numbers(10, 20, 30); // 60
;     int64_t res = square(sum);                  // 3600
;     _exit(0);
; }
; ==============================================================================

section .text
global _start

; ------------------------------------------------------------------------------
; Function: add_three_numbers
; Signature (C): int64_t add_three_numbers(int64_t a, int64_t b, int64_t c)
;
; System V AMD64 ABI Input:
;   RDI = 1st arg: int64_t a
;   RSI = 2nd arg: int64_t b
;   RDX = 3rd arg: int64_t c
; System V AMD64 ABI Return:
;   RAX = return value (a + b + c)
; ------------------------------------------------------------------------------
add_three_numbers:
    mov rax, rdi        ; RAX = a (1st SysV arg; leaf function needs no stack frame)
    add rax, rsi        ; RAX += b (2nd SysV arg); updates RFLAGS
    add rax, rdx        ; RAX += c (3rd SysV arg); return value in RAX
    ret                 ; Pop 8-byte return RIP from [RSP], RSP += 8, Return Address Stack predicts

; ------------------------------------------------------------------------------
; Function: square
; Signature (C): int64_t square(int64_t x)
;
; System V AMD64 ABI Input:
;   RDI = 1st arg: int64_t x
; System V AMD64 ABI Return:
;   RAX = return value (x * x)
; ------------------------------------------------------------------------------
square:
    mov rax, rdi        ; RAX = x (1st SysV arg)
    imul rax, rdi       ; Signed 64-bit mul: RAX = x * x; updates CF/OF
    ret                 ; Pop return RIP from [RSP] into RIP; RSP += 8

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; --------------------------------------------------------------------------
    ; 1. Call add_three_numbers(10, 20, 30)
    ; C equivalent: int64_t sum = add_three_numbers(10, 20, 30);
    ; --------------------------------------------------------------------------
    mov rdi, 10         ; RDI = 10 (1st SysV ABI arg: a)
    mov rsi, 20         ; RSI = 20 (2nd SysV ABI arg: b)
    mov rdx, 30         ; RDX = 30 (3rd SysV ABI arg: c)
    call add_three_numbers  ; Push next RIP to [RSP-8], RSP-=8, jump to add_three_numbers
    ; Result is returned in RAX (= 60)

    ; --------------------------------------------------------------------------
    ; 2. Call square(sum) -> square(60) = 3600
    ; C equivalent: int64_t res = square(sum);
    ; --------------------------------------------------------------------------
    mov rdi, rax        ; RDI = RAX (60) — forward return value into 1st arg register
    call square         ; Push next RIP to [RSP-8], RSP-=8, jump to square
    ; Result is returned in RAX (= 3600)

    ; --------------------------------------------------------------------------
    ; 3. Clean exit
    ; C equivalent: _exit(0);
    ; --------------------------------------------------------------------------
    mov rax, 60         ; RAX = SYS_exit (60)
    xor rdi, rdi        ; RDI = 0 (status = 0; dependency-breaking zero idiom)
    syscall             ; Ring-3 -> Ring-0 trap: _exit(0)
