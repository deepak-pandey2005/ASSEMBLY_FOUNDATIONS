# GAS (AT&T Syntax) Equivalent for Module 08: Debugging with GDB
#
# CPU Execution Visual — GDB Single-Step (`si`) & Register Inspection:
#
#   ┌─────────────────────────────────────────────────────────────────────────┐
#   │ movq $0x2A, %rax ──> %rax = 0x000000000000002A (42)                     │
#   │        │                                                                │
#   │        ▼  (GDB: `i r rax rdi` / `x/i $rip`)                             │
#   │ movq %rax, %rdi  ──> %rdi = 0x000000000000002A (42)                     │
#   │ movl $60, %eax   ──> %rax = 0x000000000000003C (60, upper 32b zeroed)   │
#   │        │                                                                │
#   │        ▼  syscall (Ring-3 -> Ring-0 trap: _exit(42))                    │
#   └─────────────────────────────────────────────────────────────────────────┘

.section .text                  # Executable code segment (with DWARF debug info if -g)
.global _start                  # Export entry point for ELF linker
_start:
    movq $0x2A, %rax            # %rax = 42 (0x2A); 64-bit imm mov, RFLAGS untouched
    movq %rax, %rdi             # %rdi = 42 (1st syscall arg: exit status)
    movl $60, %eax              # %eax = 60 (SYS_exit; 32-bit write zeroes %rax[63:32])
    syscall                     # Ring-3 -> Ring-0 trap: _exit(42)
