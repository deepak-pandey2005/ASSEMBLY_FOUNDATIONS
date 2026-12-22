; Kata Solution (06_system_calls): Write 3 bytes 'OK\n' to stdout (fd=1) via sys_write (1)
;
; CPU Execution Visual — Ring-3 -> Ring-0 Syscall ABI (sys_write + sys_exit):
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ EAX=1 (SYS_write), EDI=1 (stdout), RSI=&msg (RIP-rel), EDX=3            │
;   │   ──> syscall (RCX=RIP, R11=RFLAGS; CPL 3 -> CPL 0)                     │
;   │       Kernel copies 3 bytes ("OK\n") to stdout; returns RAX = 3         │
;   │ EAX=60 (SYS_exit), EDI=0 (xor zeroing idiom)                            │
;   │   ──> syscall ──> Kernel terminates process with exit code 0            │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .data                   ; Initialized read-write data section
msg: db 'OK', 10                ; 3 bytes: 'O' (0x4F), 'K' (0x4B), '\n' (0x0A)
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov eax, 1                  ; EAX = 1 (SYS_write); zeroes RAX[63:32]
    mov edi, 1                  ; EDI = 1 (STDOUT_FILENO); zeroes RDI[63:32]
    lea rsi, [rel msg]          ; RSI = RIP + offset(msg) (PIC-safe buffer pointer via AGU)
    mov edx, 3                  ; EDX = 3 (byte count); zeroes RDX[63:32]
    syscall                     ; Ring-3 -> Ring-0 trap: write(1, msg, 3)
    mov eax, 60                 ; EAX = 60 (SYS_exit); zeroes RAX[63:32]
    xor edi, edi                ; EDI = 0 (exit status = 0; dependency-breaking zero idiom)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
