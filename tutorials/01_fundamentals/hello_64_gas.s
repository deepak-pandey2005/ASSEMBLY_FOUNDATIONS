# GAS (AT&T Syntax) Equivalent for Module 01: Fundamentals
#
# CPU Execution Visual — RIP-Relative Addressing & Syscall Transition:
#
#   [RIP + disp32]  --->  Effective Address of msg in .data (PIC-safe!)
#          |
#          v  leaq msg(%rip), %rsi   (AGU computes address, no memory read, RFLAGS untouched)
#   +-------------------------------------------------------------------+
#   | Syscall Registers (AT&T: src -> dst):                             |
#   |   %rax = 1 (SYS_write)   %rdi = 1 (stdout)                        |
#   |   %rsi = &msg            %rdx = len (20 bytes)                    |
#   +-------------------------------------------------------------------+
#          |
#          v  syscall  (RIP->%rcx, RFLAGS->%r11, Ring-3 -> Ring-0)
#   Kernel writes 20 bytes to fd 1, returns count in %rax.
#          |
#          v  movq $60, %rax; xorq %rdi, %rdi; syscall  (sys_exit(0))

.section .data                  # Initialized read/write data segment
msg: .ascii "[GAS] Hello x86-64!\n"  # 20-byte ASCII string (no null terminator)
len = . - msg                   # Assembler-time constant: current location '.' minus msg

.section .text                  # Executable code segment (RX permissions)
.global _start                  # Export _start symbol for ELF linker (ld)
_start:
    movq $1, %rax               # %rax = 1 (SYS_write syscall number)
    movq $1, %rdi               # %rdi = 1 (1st arg: STDOUT_FILENO)
    leaq msg(%rip), %rsi        # %rsi = RIP + offset(msg) (2nd arg: PIC-safe pointer via AGU)
    movq $len, %rdx             # %rdx = 20 (3rd arg: byte count)
    syscall                     # Ring-3 -> Ring-0 trap; clobbers %rcx/%r11, returns count in %rax
    movq $60, %rax              # %rax = 60 (SYS_exit syscall number)
    xorq %rdi, %rdi             # %rdi = 0 (exit status = 0; dependency-breaking zero idiom, ZF=1)
    syscall                     # Ring-3 -> Ring-0: terminate process immediately
