# GAS (AT&T Syntax) Equivalent for Module 05: Stack & Functions (SysV ABI)
#
# CPU Execution Visual — Leaf Call via AGU (leal) & Return Address Stack:
#
#   _start: %edi = 20 (1st arg), %esi = 22 (2nd arg)
#          |
#          v  call add2   (%rsp -= 8; *%rsp = return RIP; RIP = add2)
#   +-------------------------------------------------------------------+
#   | add2: leal (%rdi,%rsi,1), %eax                                    |
#   |   AGU computes %rdi + %rsi*1 = 42 -> %eax (upper 32b zeroed!)     |
#   |   RFLAGS untouched; no stack frame needed (leaf function).        |
#   +-------------------------------------------------------------------+
#          |
#          v  ret         (RIP = *%rsp; %rsp += 8; RAS predicts return)
#   _start: %edi = %eax (42), %eax = 60 (SYS_exit), syscall -> _exit(42)

.section .text                  # Executable code segment
.global _start                  # Export entry point for ELF linker
add2:
    leal (%rdi,%rsi,1), %eax    # 32-bit AGU add: %eax = %edi + %esi = 42 (zeroes %rax[63:32])
    ret                         # Pop 8-byte return address from (%rsp) into RIP, %rsp += 8
_start:
    movl $20, %edi              # %edi = 20 (1st SysV arg; zeroes %rdi[63:32])
    movl $22, %esi              # %esi = 22 (2nd SysV arg; zeroes %rsi[63:32])
    call add2                   # Push return RIP onto stack, jump to add2
    movl %eax, %edi             # %edi = 42 (return value -> 1st syscall arg)
    movl $60, %eax              # %eax = 60 (SYS_exit)
    syscall                     # Ring-3 -> Ring-0 kernel trap: _exit(42)
