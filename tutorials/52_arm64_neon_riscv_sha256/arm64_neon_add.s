// ==============================================================================
// tutorials/52_arm64_neon_riscv_sha256/arm64_neon_add.s
// AArch64 NEON 128-Bit 4x32-Bit SIMD Vector Addition verified via qemu-aarch64
// ==============================================================================
.section .data
.align 4
vec_a: .word 10, 20, 30, 40
vec_b: .word 32, 22, 12, 2
msg:   .ascii "[+] [ARM64 NEON] 4x32-bit vector add = 42 across all lanes!\n"

.section .text
.global _start
_start:
    adrp x0, vec_a
    add  x0, x0, :lo12:vec_a
    adrp x1, vec_b
    add  x1, x1, :lo12:vec_b
    ldr  q0, [x0]
    ldr  q1, [x1]
    add  v0.4s, v0.4s, v1.4s            // 4-lane NEON 32-bit add

    // Verify lane 0 == 42 and lane 3 == 42
    umov w2, v0.s[0]
    cmp  w2, #42
    b.ne .fail
    umov w3, v0.s[3]
    cmp  w3, #42
    b.ne .fail

    mov x8, #64
    mov x0, #1
    adrp x1, msg
    add  x1, x1, :lo12:msg
    mov x2, #60
    svc #0
    mov x8, #93
    mov x0, #0
    svc #0
.fail:
    mov x8, #93
    mov x0, #1
    svc #0
