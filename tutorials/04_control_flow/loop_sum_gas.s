# GAS (AT&T Syntax) Equivalent for Module 04: Control Flow
#
# CPU Execution Visual — Macro-Op Fused Countdown Loop (dec + jnz):
#
#   xorl %eax, %eax   -->  %rax = 0  (accumulator)
#   movl $9, %ecx     -->  %rcx = 9  (countdown index)
#          |
#          v
#   +--> 1: addl %ecx, %eax   (%eax += %ecx: 9+8+7+6+5+4+3+2+1 = 45)
#   |       decl %ecx         (%ecx--; sets ZF=1 when %ecx hits 0; CF untouched)
#   |       jnz 1b            (macro-op fused with decl! taken 8x, fall-through 1x)
#   +-------+
#          |  (%ecx == 0, ZF == 1)
#          v
#   subl $3, %eax     -->  %eax = 45 - 3 = 42
#   movl %eax, %edi   -->  %rdi = 42  (exit status; upper 32b zeroed)
#   movl $60, %eax    -->  %rax = 60  (SYS_exit)
#   syscall           -->  Ring-3 -> Ring-0: _exit(42)

.section .text                  # Executable code segment
.global _start                  # Export entry point for ELF linker
_start:
    xorl %eax, %eax             # %eax = 0 (32-bit zeroing idiom, zeroes %rax[63:32])
    movl $9, %ecx               # %ecx = 9 (loop counter, zeroes %rcx[63:32])
1:                              # GAS local numeric label '1'
    addl %ecx, %eax             # %eax += %ecx (accumulates 9 down to 1)
    decl %ecx                   # %ecx -= 1; sets ZF=1 when %ecx reaches 0 (fuses with jnz)
    jnz 1b                      # Jump backward ('b') to label 1 if ZF == 0
    subl $3, %eax               # %eax = 45 - 3 = 42 (updates ZF/SF/CF/OF)
    movl %eax, %edi             # %edi = 42 (1st syscall arg; zeroes %rdi[63:32])
    movl $60, %eax              # %eax = 60 (SYS_exit)
    syscall                     # Ring-3 -> Ring-0 kernel trap: _exit(42)
