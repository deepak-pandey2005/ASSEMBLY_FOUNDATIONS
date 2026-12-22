# GAS (AT&T Syntax) Equivalent for Module 03: Arithmetic & Logic
#
# CPU Execution Visual — 32-bit ALU Pipeline & Zero-Extension:
#
#   ┌─────────────────────────────────────────────────────────────────────────┐
#   │ movl $15, %eax    ──> RAX = [ 0x00000000 | 0x0000000F ] (15)            │
#   │       │                                                                 │
#   │       ▼  imull $3, %eax   (signed 32-bit mul -> 45, upper 32b zeroed)   │
#   │ RAX = [ 0x00000000 | 0x0000002D ] (45), CF=0, OF=0                      │
#   │       │                                                                 │
#   │       ▼  subl $3, %eax    (32-bit sub -> 42, ZF=0, SF=0, CF=0)          │
#   │ RAX = [ 0x00000000 | 0x0000002A ] (42)                                  │
#   │       │                                                                 │
#   │       ├──> movl %eax, %edi  ──> RDI = 42  (32b write zeroes RDI[63:32]) │
#   │       ├──> movl $60, %eax   ──> RAX = 60  (SYS_exit)                    │
#   │       └──> syscall          ──> Ring-3 -> Ring-0: _exit(42)             │
#   └─────────────────────────────────────────────────────────────────────────┘

.section .text                  # Executable code segment
.global _start                  # Entry point for ELF linker
_start:
    movl $15, %eax              # %eax = 15 (32-bit write auto-zeroes %rax[63:32])
    imull $3, %eax              # %eax = 15 * 3 = 45 (32-bit signed mul; updates CF/OF)
    subl $3, %eax               # %eax = 45 - 3 = 42 (updates ZF/SF/CF/OF/AF/PF)
    movl %eax, %edi             # %edi = 42 (1st syscall arg; auto-zeroes %rdi[63:32])
    movl $60, %eax              # %eax = 60 (SYS_exit syscall number)
    syscall                     # Trap to Ring-0 kernel: process exits with status 42
