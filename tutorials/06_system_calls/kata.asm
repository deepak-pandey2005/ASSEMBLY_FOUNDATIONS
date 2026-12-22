; Kata (06_system_calls): Write 3 bytes 'OK\n' to stdout (fd=1) via sys_write (1)
;
; CPU Execution Visual — sys_write & sys_exit Syscall ABI:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [TODO: RAX=1 (SYS_write), RDI=1 (stdout), RSI=msg, RDX=3 ──> syscall]   │
;   │        │                                                                │
;   │        ▼  Ring-3 -> Ring-0 (RIP->RCX, RFLAGS->R11) -> writes "OK\n"     │
;   │ mov eax, 60  ──> RAX = 60 (SYS_exit; 32-bit write zeroes RAX[63:32])    │
;   │ xor edi, edi ──> RDI = 0  (zeroing idiom: clears RDI, sets ZF=1)        │
;   │ syscall      ──> Ring-3 -> Ring-0: _exit(0)                             │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .data                   ; Initialized read-write data section
msg: db 'OK', 10                ; 3 bytes: 'O' (0x4F), 'K' (0x4B), '\n' (0x0A)
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    ; TODO: sys_write(1, msg, 3)
    mov eax, 60                 ; EAX = 60 (SYS_exit); auto-zeroes RAX[63:32]
    xor edi, edi                ; EDI = 0 (exit status = 0; zeroes RDI[63:32], ZF=1)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: _exit(0)
