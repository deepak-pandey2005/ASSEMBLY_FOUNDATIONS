// ==============================================================================
// tutorials/46_arm64_riscv_qemu_labs/arm64_lab.s
// Runnable ARM64 (AArch64) Linux Assembly: Sum 1..10 + write() + exit(0)
// Fixed 32-bit (4-byte) little-endian instruction encoding
// ==============================================================================
//
// AArch64 CPU EXECUTION & LINUX SYSCALL PIPELINE:
// +----------------------------------------------------------------------------+
// | [1] Accumulator Loop (64-bit GPRs X1=sum, X2=i, NZCV flags):               |
// |       X1 = 0, X2 = 1                                                       |
// |       loop: X1 += X2 ; X2 += 1 ; cmp X2, #11 (sets N,Z,C,V via X2 - 11)    |
// |       b.lt 1b  (branch if N != V, i.e., X2 < 11) --> runs 10 iterations    |
// | [2] PC-Relative Page Addressing (4KB page + 12-bit offset):                |
// |       adrp x1, msg        --> X1 = (PC & ~0xFFF) + PageOffset(msg)         |
// |       add  x1, x1, :lo12:msg --> X1 += msg[11:0] (exact 64-bit pointer)    |
// | [3] EL0 (User) -> EL1 (Kernel) Transition via `svc #0`:                    |
// |       X8 = 64 (sys_write), X0 = 1 (stdout), X1 = &msg, X2 = len            |
// |       svc #0  (Supervisor Call -> kernel reads X8, returns in X0)          |
// |       X8 = 93 (sys_exit),  X0 = 0 --> svc #0                               |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
msg: .ascii "[+] [ARM64 QEMU] Sum 1..10 = 55 verified!\n"
len = . - msg

.section .text
.global _start
_start:
    // Sum 1..10 in x1 (X1 = accumulator, X2 = loop counter)
    mov x1, #0                      // X1 = 0 (encoded as MOVZ X1, #0)
    mov x2, #1                      // X2 = 1 (encoded as MOVZ X2, #1)
1:
    add x1, x1, x2                  // X1 = X1 + X2 (64-bit integer ALU)
    add x2, x2, #1                  // X2 = X2 + 1
    cmp x2, #11                     // Alias for SUBS XZR, X2, #11 (updates NZCV flags)
    b.lt 1b                         // Branch backward to label 1 if signed X2 < 11 (N != V)

    // Verify x1 == 55
    cmp x1, #55                     // SUBS XZR, X1, #55 (sets Z=1 if X1 == 55)
    b.ne .fail                      // Branch if Z == 0 (mismatch)

    // sys_write(1, msg, len) -> AArch64 Linux ABI: syscall# in X8, args in X0..X5
    mov x8, #64                     // X8 = 64 (__NR_write on AArch64)
    mov x0, #1                      // X0 = 1 (STDOUT_FILENO)
    adrp x1, msg                    // X1 = 4KB-aligned page base of msg (PC-relative)
    add x1, x1, :lo12:msg           // X1 = X1 + low 12 bits of msg address
    mov x2, #len                    // X2 = byte count of msg
    svc #0                          // Supervisor Call: EL0 -> EL1 kernel trap

    // sys_exit(0) -> syscall #93 in x8
    mov x8, #93                     // X8 = 93 (__NR_exit on AArch64)
    mov x0, #0                      // X0 = 0 (EXIT_SUCCESS)
    svc #0                          // Terminate process

.fail:
    mov x8, #93                     // X8 = 93 (__NR_exit)
    mov x0, #1                      // X0 = 1 (EXIT_FAILURE)
    svc #0
