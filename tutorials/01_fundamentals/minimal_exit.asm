; ==============================================================================
; Program: minimal_exit.asm
; Description: The absolute minimal working x86-64 ELF program.
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Minimal Ring-3 -> Ring-0 Exit Flow:
;
;   [User Space: Ring 3]
;     RAX <-- 60   (SYS_exit syscall number)
;     RDI <-- 42   (1st arg: exit status code)
;          |
;          v  syscall  (CPU saves RIP->RCX, RFLAGS->R11, enters LSTAR MSR handler)
;   +-----------------------------------------------------------------------+
;   | [Kernel Space: Ring 0 — do_exit(42)]                                  |
;   |   Reads RAX=60 -> dispatches sys_exit_table[60]                       |
;   |   Reads RDI=42 -> stores exit code (42 << 8) for parent wait4()       |
;   |   Frees page tables, FDs, and process task_struct                     |
;   +-----------------------------------------------------------------------+
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
;
; int main(void) {
;     _exit(42); // returns 42 to OS (view with `echo $?`)
; }
; ==============================================================================

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; C equivalent:
    ;   _exit(42);
    ;
    ; Linux x86-64 System V Calling Convention:
    ;   RAX = 60 (syscall number for SYS_exit)
    ;   RDI = 42 (1st argument: int status)
    ; --------------------------------------------------------------------------
    mov rax, 60     ; rax = 60 (syscall number for SYS_exit; 64-bit reg write, RFLAGS unchanged)
    mov rdi, 42     ; rdi = 42 (exit status code: 42; passed in 1st System V syscall arg reg)
    syscall         ; invoke Linux kernel (Ring 3 -> Ring 0) to terminate process; never returns
