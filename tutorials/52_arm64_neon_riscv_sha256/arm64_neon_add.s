// ==============================================================================
// tutorials/52_arm64_neon_riscv_sha256/arm64_neon_add.s
// AArch64 NEON 128-Bit 4x32-Bit SIMD Vector Addition verified via qemu-aarch64
// ==============================================================================
//
// AArch64 NEON 128-BIT VECTOR EXECUTION VISUAL (V0.4S + V1.4S -> V0.4S):
// +----------------------------------------------------------------------------+
// | `ldr q0, [x0]` loads 16 bytes (128 bits) into NEON vector register V0/Q0:  |
// |   V0.4S (vec_a): [  40  |  30  |  20  |  10  ]  (4x 32-bit lanes)          |
// |   V1.4S (vec_b): [   2  |  12  |  22  |  32  ]                             |
// |                    |      |      |      |                                  |
// |   `add v0.4s, v0.4s, v1.4s` (Single NEON SIMD instruction)                 |
// |                    v      v      v      v                                  |
// |   V0.4S (sum)  : [  42  |  42  |  42  |  42  ]                             |
// |                                                                            |
// | Extract lanes to GPRs: `umov w2, v0.s[0]` (42) & `umov w3, v0.s[3]` (42)   |
// | sys_write(X8=64, X0=1, X1=&msg, X2=60) -> svc #0 -> sys_exit(0)            |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
.align 4
vec_a: .word 10, 20, 30, 40
vec_b: .word 32, 22, 12, 2
msg:   .ascii "[+] [ARM64 NEON] 4x32-bit vector add = 42 across all lanes!\n"

.section .text
.global _start
_start:
    adrp x0, vec_a                  // X0 = 4KB page base of vec_a
    add  x0, x0, :lo12:vec_a        // X0 = &vec_a[0]
    adrp x1, vec_b                  // X1 = 4KB page base of vec_b
    add  x1, x1, :lo12:vec_b        // X1 = &vec_b[0]
    ldr  q0, [x0]                   // 128-bit NEON load of vec_a -> Q0 (V0)
    ldr  q1, [x1]                   // 128-bit NEON load of vec_b -> Q1 (V1)
    add  v0.4s, v0.4s, v1.4s        // 4-lane parallel 32-bit integer add: V0.4S += V1.4S

    // Verify lane 0 == 42 and lane 3 == 42 (umov moves SIMD lane -> 32-bit GPR W-reg)
    umov w2, v0.s[0]                // Extract lane 0 (32-bit) -> W2 (zeros X2[63:32])
    cmp  w2, #42                    // SUBS WZR, W2, #42 (updates NZCV)
    b.ne .fail                      // Branch if Z == 0
    umov w3, v0.s[3]                // Extract lane 3 (32-bit) -> W3 (zeros X3[63:32])
    cmp  w3, #42                    // Compare lane 3 == 42
    b.ne .fail

    // sys_write(1, msg, 60) -> EL0 to EL1 trap
    mov x8, #64                     // X8 = 64 (__NR_write on AArch64)
    mov x0, #1                      // X0 = 1 (STDOUT_FILENO)
    adrp x1, msg                    // X1 = page base of msg
    add  x1, x1, :lo12:msg          // X1 = &msg
    mov x2, #60                     // X2 = 60 bytes
    svc #0                          // Supervisor Call
    mov x8, #93                     // X8 = 93 (__NR_exit on AArch64)
    mov x0, #0                      // X0 = 0 (EXIT_SUCCESS)
    svc #0
.fail:
    mov x8, #93                     // X8 = 93 (__NR_exit)
    mov x0, #1                      // X0 = 1 (EXIT_FAILURE)
    svc #0
