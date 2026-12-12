# Module 46: Cross-Architecture ARM64 & RISC-V Labs (QEMU Verified)

Runnable zero-libc **AArch64** (`arm64_lab.s`) and **RV64I** (`riscv64_lab.s`) ELF binaries assembled with `clang` + `ld.lld` and executed under `qemu-aarch64` and `qemu-riscv64`.

## Byte-by-Byte Fixed 32-Bit RISC Instruction Encoding (4 Bytes)
```text
ARM64 (A64):  [31 sf] [30..24 op] [23..10 imm/sh] [9..5 Rn] [4..0 Rd]   (4 B LE)
RISC-V (I):   [31..20 imm12] [19..15 rs1] [14..12 f3] [11..7 rd] [6..0 op] (4 B LE)
```
