; ==============================================================================
; Program: stack_frame.asm
; Description: Function prolog, epilog, stack alignment, and local stack variables
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Stack Frame Layout (High -> Low Addresses):
;
;   _start: RSP = 16n (aligned before call)
;          |
;          v  call compute_locals  (RSP = 16n - 8; pushes return RIP)
;          v  push rbp             (RSP = 16n - 16; 16-byte aligned!)
;          v  mov rbp, rsp; sub rsp, 16  (RSP = 16n - 32; 16-byte aligned!)
;
;   +-----------------------------------+  High Address
;   | [rbp + 8]   Return RIP (_start)   |  <-- pushed by CALL
;   | [rbp + 0]   Saved Caller RBP      |  <-- RBP points here
;   | [rbp - 8]   local a = 15 (x + 5)  |  <-- 8 bytes
;   | [rbp - 16]  local b = 30 (a * 2)  |  <-- RSP points here (16B aligned)
;   +-----------------------------------+  Low Address
;
;   Epilog: mov rsp, rbp; pop rbp; ret  -->  RAX = a + b = 45, RSP = 16n
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; int64_t compute_locals(int64_t x) {
;     int64_t a = x + 5;
;     int64_t b = a * 2;
;     return a + b;
; }
;
; int main(void) {
;     int64_t res = compute_locals(10); // a = 15, b = 30, res = 45
;     _exit(0);
; }
; ==============================================================================

section .text
global _start

; ------------------------------------------------------------------------------
; Function: compute_locals
; Signature (C): int64_t compute_locals(int64_t x)
;
; Stack Frame Layout:
;   [rbp]      = Saved Caller's RBP
;   [rbp - 8]  = local variable int64_t a
;   [rbp - 16] = local variable int64_t b
; ------------------------------------------------------------------------------
compute_locals:
    ; === PROLOG (Setting up the stack frame) ===
    push rbp                ; Save caller's frame pointer ([RSP-8] = RBP; RSP -= 8)
    mov  rbp, rsp           ; Anchor RBP as fixed base pointer for this frame
    sub  rsp, 16            ; Reserve 16B for locals (keeps RSP 16-byte aligned per SysV ABI)

    ; Local variable 'a' stored at [rbp - 8]
    ; C equivalent: int64_t a = x + 5;
    mov  rax, rdi           ; RAX = x (10, from 1st SysV arg RDI)
    add  rax, 5             ; RAX = x + 5 = 15 (updates RFLAGS)
    mov  [rbp - 8], rax     ; Store local 'a' to stack slot [RBP - 8]

    ; Local variable 'b' stored at [rbp - 16]
    ; C equivalent: int64_t b = a * 2;
    mov  rax, [rbp - 8]     ; Reload local 'a' (15) from stack (store-to-load forwarded)
    shl  rax, 1             ; RAX = a * 2 = 30 (1-bit left shift)
    mov  [rbp - 16], rax    ; Store local 'b' to stack slot [RBP - 16]

    ; Compute return value: a + b
    ; C equivalent: return a + b;
    mov  rax, [rbp - 8]     ; RAX = a (15)
    add  rax, [rbp - 16]    ; RAX = a + b = 45 (SysV ABI return value in RAX)

    ; === EPILOG (Tearing down the stack frame) ===
    mov  rsp, rbp           ; Reclaim 16B locals by snapping RSP back to RBP
    pop  rbp                ; Restore caller's RBP; RSP += 8
    ret                     ; Pop return RIP into RIP; RSP += 8

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; --------------------------------------------------------------------------
    ; Call compute_locals(10)
    ; C equivalent: int64_t res = compute_locals(10);
    ; Expected: a = 15, b = 30, return = 45
    ; --------------------------------------------------------------------------
    mov  rdi, 10            ; RDI = 10 (1st SysV ABI arg: x)
    call compute_locals     ; Push return RIP, jump to compute_locals; RAX = 45 on return

    ; Exit
    ; C equivalent: _exit(0);
    mov  rax, 60            ; RAX = SYS_exit (60)
    xor  rdi, rdi           ; RDI = 0 (status = 0; dependency-breaking zero idiom)
    syscall                 ; Ring-3 -> Ring-0 kernel trap: _exit(0)
