# GAS (AT&T Syntax) Equivalent for Module 07: Strings & Arrays
#
# CPU Execution Visual — SIB Byte-Scan Loop (cmpb + je Macro-Op Fusion):
#
#   leaq s(%rip), %rdi  -->  %rdi = &"Assembly\0" (RIP-relative AGU)
#   xorl %eax, %eax     -->  %eax = 0 (length index)
#          |
#          v
#   +--> 1: cmpb $0, (%rdi,%rax,1)  (SIB L1d read: s[%rax] - 0, sets ZF=1 on '\0')
#   |       je 2f                   (macro-op fused! exits loop when byte == 0)
#   |       incl %eax               (%eax++: 0->1->...->8)
#   |       jmp 1b
#   +-------+
#          v
#   2: movl %eax, %edi  -->  %rdi = 8; %eax = 60; syscall -> _exit(8)

.section .data                  # Initialized data segment
s: .asciz "Assembly"            # Null-terminated ASCII string (9 bytes incl. '\0')
.section .text                  # Executable code segment
.global _start                  # Export entry point for ELF linker
_start:
    leaq s(%rip), %rdi          # %rdi = RIP + offset(s) (PIC-safe base pointer)
    xorl %eax, %eax             # %eax = 0 (index/length counter; zeroes %rax[63:32])
1:                              # Local numeric loop label
    cmpb $0, (%rdi,%rax,1)      # Compare 1 byte at *(%rdi + %rax*1) with 0 (sets ZF)
    je 2f                       # Jump forward ('f') to label 2 if byte == '\0' (ZF=1)
    incl %eax                   # %eax += 1 (zeroes %rax[63:32]; preserves CF)
    jmp 1b                      # Unconditional jump backward ('b') to label 1
2:                              # Loop exit label
    movl %eax, %edi             # %edi = 8 (exit status = strlen; zeroes %rdi[63:32])
    movl $60, %eax              # %eax = 60 (SYS_exit)
    syscall                     # Ring-3 -> Ring-0 trap: _exit(8)
