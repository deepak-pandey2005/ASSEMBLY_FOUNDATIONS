# GAS (AT&T Syntax) Equivalent for Module 06: System Calls
#
# CPU Execution Visual — 32-bit Register Zero-Extension + RIP-Relative Syscall:
#
#   ┌─────────────────────────────────────────────────────────────────────────┐
#   │ %eax = 1 (SYS_write)    %edi = 1 (stdout)                               │
#   │ %rsi = msg(%rip)        %edx = len (23 bytes) [32b writes zero upper32] │
#   │        │                                                                │
#   │        ▼  syscall (Ring-3 -> Ring-0: RIP->%rcx, RFLAGS->%r11)           │
#   │ Kernel copies 23 bytes from %rsi -> fd 1; returns 23 in %rax.           │
#   │        │                                                                │
#   │        ▼  movl $60, %eax; xorl %edi, %edi; syscall ──> _exit(0)         │
#   └─────────────────────────────────────────────────────────────────────────┘

.section .data                  # Initialized data segment
msg: .ascii "[GAS] Syscall write OK\n"  # 23-byte ASCII string
len = . - msg                   # Assembler-time byte length (23)
.section .text                  # Executable code segment
.global _start                  # Export entry point for ELF linker
_start:
    movl $1, %eax               # %eax = 1 (SYS_write; zeroes %rax[63:32])
    movl $1, %edi               # %edi = 1 (STDOUT_FILENO; zeroes %rdi[63:32])
    leaq msg(%rip), %rsi        # %rsi = RIP + offset(msg) (PIC-safe pointer via AGU)
    movl $len, %edx             # %edx = 23 (byte count; zeroes %rdx[63:32])
    syscall                     # Ring-3 -> Ring-0 trap: write(1, msg, 23)
    movl $60, %eax              # %eax = 60 (SYS_exit; zeroes %rax[63:32])
    xorl %edi, %edi             # %edi = 0 (status = 0; dependency-breaking zero idiom)
    syscall                     # Ring-3 -> Ring-0 trap: _exit(0)
