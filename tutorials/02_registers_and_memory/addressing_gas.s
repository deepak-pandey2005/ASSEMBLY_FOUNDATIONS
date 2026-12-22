# GAS (AT&T Syntax) Equivalent for Module 02: Registers & Addressing
#
# CPU Execution Visual — SIB (Scale-Index-Base) Effective Address Calculation:
#
#   leaq arr(%rip), %rbx   -->  %rbx = &arr[0] (Base pointer via RIP-relative AGU)
#   movq $3, %rcx          -->  %rcx = 3       (Index)
#                               Scale = 8      (sizeof(int64_t))
#
#   Effective Address = Base (%rbx) + Index (%rcx) * Scale (8) + Disp (0)
#                     = &arr[0] + 3 * 8 = &arr[3]
#          |
#          v  movq (%rbx,%rcx,8), %rdi   (L1d cache read: 8 bytes -> %rdi = 42)
#   +--------------------------------------------------------------------+
#   | %rax = 60 (SYS_exit)   %rdi = 42 (exit status)                     |
#   +--------------------------------------------------------------------+
#          |
#          v  syscall  (Ring-3 -> Ring-0 kernel exit with status 42)

.section .data                  # Initialized read-write data section
arr: .quad 10, 20, 30, 42       # 4 x 64-bit integers (32 bytes contiguous)
.section .text                  # Executable code section
.global _start                  # Export entry point for ELF linker
_start:
    leaq arr(%rip), %rbx        # %rbx = RIP + offset(arr) = &arr[0] (AGU only, no mem read)
    movq $3, %rcx               # %rcx = 3 (array index; RFLAGS untouched)
    movq (%rbx,%rcx,8), %rdi    # SIB addressing: %rdi = *(%rbx + %rcx*8) = arr[3] = 42
    movq $60, %rax              # %rax = 60 (SYS_exit syscall number)
    syscall                     # Trap to Ring-0 kernel: _exit(42)
