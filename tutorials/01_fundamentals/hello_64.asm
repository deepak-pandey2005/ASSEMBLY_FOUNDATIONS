; ==============================================================================
; Program: hello_64.asm
; Description: 64-bit Linux "Hello, World!" with step-by-step register breakdown.
; Architecture: x86-64 (AMD64) Linux
; Assembler: NASM (Intel syntax)
;
; ==============================================================================
; CPU Execution Visual — Ring-3 -> Ring-0 Syscall Transition & Register Flow:
;
;   [User Space: Ring 3]
;     RAX = 1        (SYS_write)
;     RDI = 1        (fd = STDOUT_FILENO)
;     RSI = &msg     (virtual address of string in .data)
;     RDX = 29       (byte count: msg_len)
;          |
;          v  syscall  (saves RIP->RCX, RFLAGS->R11, switches CPL 3->0)
;   +-----------------------------------------------------------------------+
;   | [Kernel Space: Ring 0 — Linux sys_write()]                            |
;   |   Reads RAX, RDI, RSI, RDX; copies 29 bytes from user virtual memory  |
;   |   to stdout tty/pipe buffer; writes bytes written (29) into RAX.      |
;   +-----------------------------------------------------------------------+
;          |
;          v  sysretq  (restores RCX->RIP, R11->RFLAGS, switches CPL 0->3)
;   [User Space: Ring 3]
;     RAX = 60       (SYS_exit)
;     RDI = 0        (xor rdi, rdi -> dependency-breaking zero idiom, ZF=1)
;          |
;          v  syscall  (kernel terminates process, reclaims address space)
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
;
; int main(void) {
;     const char msg[] = "Hello, Assembly Foundations!\n";
;     write(STDOUT_FILENO, msg, sizeof(msg) - 1); // STDOUT_FILENO = 1
;     _exit(0);
; }
; ==============================================================================

section .data
    ; C equivalent: const char msg[] = "Hello, Assembly Foundations!\n";
    ; 10 is the ASCII newline character ('\n').
    msg: db "Hello, Assembly Foundations!", 10

    ; C equivalent: sizeof(msg) - 1 (or strlen(msg))
    ; ($ - msg) = current offset minus start of msg = length in bytes.
    msg_len: equ $ - msg

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. WRITE TO STDOUT
    ;
    ; C equivalent:
    ;   write(/* fd = */ 1, /* buf = */ msg, /* count = */ msg_len);
    ;
    ; Linux x86-64 System V Calling Convention:
    ;   RAX = syscall number (1 is SYS_write)
    ;   RDI = 1st arg: file descriptor (1 is STDOUT_FILENO)
    ;   RSI = 2nd arg: pointer to buffer (const void *buf)
    ;   RDX = 3rd arg: count of bytes to write (size_t count)
    ; --------------------------------------------------------------------------
    mov rax, 1              ; rax = 1 (syscall: sys_write; 64-bit immediate mov, no RFLAGS change)
    mov rdi, 1              ; rdi = 1 (int fd = STDOUT_FILENO, 1st syscall arg)
    mov rsi, msg            ; rsi = &msg[0] (64-bit virtual address of .data buffer, 2nd arg)
    mov rdx, msg_len        ; rdx = 29 (size_t count, 3rd arg)
    syscall                 ; Ring-3 -> Ring-0: CPU saves RIP in RCX, RFLAGS in R11, enters kernel
                            ; On return: RAX = bytes written (29) or -errno; RCX & R11 clobbered

    ; --------------------------------------------------------------------------
    ; 2. EXIT CLEANLY
    ;
    ; C equivalent:
    ;   _exit(0);
    ;
    ; Linux x86-64 System V Calling Convention:
    ;   RAX = syscall number (60 is SYS_exit)
    ;   RDI = 1st arg: exit status code (int status = 0)
    ; --------------------------------------------------------------------------
    mov rax, 60             ; rax = 60 (syscall: sys_exit)
    xor rdi, rdi            ; rdi = 0  (exit status code = 0); sets ZF=1, PF=1, clears CF/OF/SF
                            ; (xor reg, reg breaks false register dependencies in OoO CPU rename unit)
    syscall                 ; Ring-3 -> Ring-0: kernel terminates process and never returns
