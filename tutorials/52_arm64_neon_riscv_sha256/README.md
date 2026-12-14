# Module 52: ARM64 NEON SIMD & RISC-V SHA-256 (QEMU Verified)

Demonstrates **AArch64 NEON** (`add v0.4s, v0.4s, v1.4s`) and **RV64I** SHA-256 compression primitives assembled with `clang` + `ld.lld` and executed in QEMU.

---

## 🔬 Byte-by-Byte Diagram & Guided Kata

```text
System V AMD64 Register & Stack Frame Layout:
  [RBP+8] Return Addr | [RBP] Saved RBP | [RBP-8..] Locals (16B aligned RSP)
```

- **Guided Kata:** Edit [`kata.asm`](kata.asm) (`Practice kata for 52_arm64_neon_riscv_sha256: return exit code 42 via sys_exit (60)`), compare with [`kata_solution.asm`](kata_solution.asm) & [`ref.c`](ref.c), and verify with `bash kata_test.sh`.
