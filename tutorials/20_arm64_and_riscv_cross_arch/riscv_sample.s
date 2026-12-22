/* ==============================================================================
 * Program: riscv_sample.s
 * Description: Clean RISC-V (RV64GC) Linux assembly reference
 * Assembler: GNU as (riscv64-linux-gnu-as)
 * ==============================================================================
 *
 * CPU EXECUTION VISUAL (RISC-V U-Mode -> S-Mode ECALL Syscall Flow):
 * ------------------------------------------------------------------------------
 *   RV64I instructions are 32-bit fixed-width (16-bit compressed with C ext).
 *   Register x0 (zero) is hardwired to 0; 'li' expands to addi rd, zero, imm.
 *
 *   U-Mode (User Space)                      S-Mode (Linux Kernel)
 *   +-------------------------------+        +-------------------------------+
 *   | a7 (x17) = 64  (sys_write #)  |        | Saves PC -> sepc              |
 *   | a0 (x10) = 1   (fd = STDOUT)  | ecall  | Sets scause = 8 (U-mode ecall)|
 *   | a1 (x11) = &msg (auipc+addi)  |------->| Dispatches sys_write(a0..a2)  |
 *   | a2 (x12) = len (byte count)   |<-------| sret returns to sepc+4; a0=ret|
 *   +-------------------------------+        +-------------------------------+
 *          |
 *          v
 *   +-------------------------------+
 *   | a7 (x17) = 93  (sys_exit #)   | ecall --> Kernel terminates process
 *   | a0 (x10) = 0   (exit status)  |
 *   +-------------------------------+
 * ============================================================================== */

.data
msg:
    .ascii "Hello from RISC-V (RV64)!\n"
len = . - msg

.text
.globl _start

_start:
    /* sys_write(fd=1, buf=msg, count=len) */
    li a7, 64                   # a7 (x17) = 64 (sys_write); pseudo-op -> addi a7, zero, 64
    li a0, 1                    # a0 (x10) = 1 (STDOUT_FILENO; 1st syscall argument)
    la a1, msg                  # a1 (x11) = &msg; pseudo-op -> auipc + addi (PC-relative address)
    li a2, len                  # a2 (x12) = len (byte count; 3rd syscall argument)
    ecall                       # Environment Call: traps U-mode -> S-mode; returns byte count in a0

    /* sys_exit(0) */
    li a7, 93                   # a7 (x17) = 93 (sys_exit in RISC-V Linux)
    li a0, 0                    # a0 (x10) = 0 (exit status 0)
    ecall                       # Environment Call: traps to kernel; terminates process
