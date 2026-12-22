// ==============================================================================
// tutorials/46_arm64_riscv_qemu_labs/riscv64_lab.s
// Runnable RISC-V (RV64I) Linux Assembly: Sum 1..10 + write() + exit(0)
// Fixed 32-bit (4-byte) instruction encoding
// ==============================================================================
//
// RV64I CPU EXECUTION & LINUX SYSCALL PIPELINE:
// +----------------------------------------------------------------------------+
// | [1] Accumulator Loop (No Flags Register! Compare+Branch in 1 instruction): |
// |       t0 = 0 (sum), t1 = 1 (i), t2 = 11 (limit)                            |
// |       loop: t0 += t1 ; t1 += 1 ; blt t1, t2, 1b  (direct reg-reg branch)   |
// | [2] PC-Relative Addressing (`lla` pseudo-insn -> `auipc` + `addi`):        |
// |       a1 = PC + hi20(msg - PC) + lo12(msg - PC)                            |
// | [3] U-Mode (User) -> S-Mode (Kernel) Transition via `ecall`:               |
// |       a7 = 64 (sys_write), a0 = 1 (stdout), a1 = &msg, a2 = 46             |
// |       ecall (Environment Call -> kernel reads a7, returns in a0)           |
// |       a7 = 93 (sys_exit),  a0 = 0 --> ecall                                |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
msg: .ascii "[+] [RISC-V 64 QEMU] Sum 1..10 = 55 verified!\n"
len = . - msg

.section .text
.global _start
_start:
    li t0, 0                        // t0 (x5) = 0 (accumulator; pseudo for addi t0, x0, 0)
    li t1, 1                        // t1 (x6) = 1 (loop counter i)
    li t2, 11                       // t2 (x7) = 11 (upper bound)
1:
    add t0, t0, t1                  // t0 = t0 + t1 (64-bit integer add)
    addi t1, t1, 1                  // t1 = t1 + 1
    blt t1, t2, 1b                  // Branch if signed t1 < t2 (RV64I has no condition flags)

    li t3, 55                       // t3 (x28) = expected sum 55
    bne t0, t3, .fail               // Direct register compare-and-branch if t0 != 55

    // sys_write(1, msg, len) -> RV64 Linux ABI: syscall# in a7, args in a0..a5
    li a7, 64                       // a7 (x17) = 64 (__NR_write on RISC-V)
    li a0, 1                        // a0 (x10) = 1 (STDOUT_FILENO)
    lla a1, msg                     // a1 (x11) = &msg (expands to auipc + addi PC-relative)
    li a2, 46                       // a2 (x12) = 46 bytes
    ecall                           // Environment Call: U-mode -> S-mode kernel trap

    // sys_exit(0) -> syscall #93 in a7
    li a7, 93                       // a7 (x17) = 93 (__NR_exit on RISC-V)
    li a0, 0                        // a0 (x10) = 0 (EXIT_SUCCESS)
    ecall                           // Terminate process

.fail:
    li a7, 93                       // a7 = 93 (__NR_exit)
    li a0, 1                        // a0 = 1 (EXIT_FAILURE)
    ecall
