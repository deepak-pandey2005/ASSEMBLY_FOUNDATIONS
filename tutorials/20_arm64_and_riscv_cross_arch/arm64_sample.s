/* ==============================================================================
 * Program: arm64_sample.s
 * Description: Clean ARM64 (AArch64) Linux assembly reference
 * Assembler: GNU as (aarch64-linux-gnu-as)
 * ==============================================================================
 *
 * CPU EXECUTION VISUAL (AArch64 EL0 User -> EL1 Kernel SVC Syscall Flow):
 * ------------------------------------------------------------------------------
 *   All AArch64 instructions are fixed-width 32-bit words (4-byte aligned).
 *
 *   EL0 (User Space)                         EL1 (Linux Kernel)
 *   +-------------------------------+        +-------------------------------+
 *   | X8  = 64   (sys_write ABI #)  |        | Saves PC+4 -> ELR_EL1         |
 *   | X0  = 1    (fd = STDOUT)      | svc #0 | Saves PSTATE -> SPSR_EL1      |
 *   | X1  = &msg (via literal pool) |------->| Dispatches sys_write(x0..x2)  |
 *   | X2  = len  (byte count)       |<-------| ERET restores EL0; X0 = bytes |
 *   +-------------------------------+        +-------------------------------+
 *          |
 *          v
 *   +-------------------------------+
 *   | X8  = 93   (sys_exit ABI #)   | svc #0 --> Kernel terminates process
 *   | X0  = 0    (exit status)      |
 *   +-------------------------------+
 * ============================================================================== */

.data
msg:
    .ascii "Hello from ARM64 (AArch64)!\n"
len = . - msg

.text
.globl _start

_start:
    /* sys_write(fd=1, buf=msg, count=len) */
    mov x8, 64                  // X8 = 64 (Linux AArch64 sys_write; assembled as MOVZ X8, #64)
    mov x0, 1                   // X0 = 1 (STDOUT_FILENO; 1st syscall argument)
    ldr x1, =msg                // Pseudo-instruction: PC-relative load of 64-bit &msg from literal pool into X1
    mov x2, len                 // X2 = len (byte count; 3rd syscall argument)
    svc #0                      // Supervisor Call: traps EL0 -> EL1; kernel reads X8, X0..X2, returns bytes in X0

    /* sys_exit(0) */
    mov x8, 93                  // X8 = 93 (Linux AArch64 sys_exit)
    mov x0, 0                   // X0 = 0 (exit status 0)
    svc #0                      // Traps EL0 -> EL1; process terminates (does not return)
