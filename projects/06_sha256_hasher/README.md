# Standalone Project 06: Pure x86-64 Assembly SHA-256 Hasher CLI

A standalone implementation of the NIST FIPS 180-4 standard **SHA-256** (Secure Hash Algorithm 256-bit) cryptographic hash function in pure Linux x86-64 assembly with **zero standard library (`libc`) dependencies**.

---

## 🎯 Architecture & Specifications

- **Pure x86-64 Assembly**: Assembled with NASM into a standalone ELF64 binary.
- **FIPS 180-4 Compliant**:
  - Initial 256-bit hash values ($H_0 \dots H_7$).
  - 64 round constant table ($K_0 \dots K_{63}$).
  - Full bitwise operations:
    - $\text{Ch}(e, f, g) = (e \land f) \oplus (\neg e \land g)$
    - $\text{Maj}(a, b, c) = (a \land b) \oplus (a \land c) \oplus (b \land c)$
    - $\Sigma_0(a) = \text{ROTR}^2(a) \oplus \text{ROTR}^{13}(a) \oplus \text{ROTR}^{22}(a)$
    - $\Sigma_1(e) = \text{ROTR}^6(e) \oplus \text{ROTR}^{11}(e) \oplus \text{ROTR}^{25}(e)$
    - $\sigma_0(x) = \text{ROTR}^7(x) \oplus \text{ROTR}^{18}(x) \oplus \text{SHR}^3(x)$
    - $\sigma_1(x) = \text{ROTR}^{17}(x) \oplus \text{ROTR}^{19}(x) \oplus \text{SHR}^{10}(x)$
  - 64-word message schedule extension ($W_0 \dots W_{63}$).
  - Standard SHA-256 padding (append `0x80`, zeroes, and 64-bit big-endian length).
- **Dual Mode Operation**:
  - Hashing string/files or verifying known vectors.
  - Can read input from standard input or a sample input file.

---

## 🚀 Building & Testing

```bash
make          # Build the standalone sha256 binary
make test     # Test against standard NIST test vector ("abc") and custom input
make clean    # Remove build artifacts
```


---

## 🔬 Byte-by-Byte Diagrams & Optimization Variants

### 1. FIPS 180-4 64-Byte Block & Padding Layout
```text
Offset:  0 .. L-1       L       L+1 .. 55 (mod 64)      56 .. 63 (mod 64)
       +--------------+------+-----------------------+-----------------------+
Block: | Message (L B)| 0x80 |   0x00 ... 0x00       | 64-bit BE BitLen (L*8)|
       +--------------+------+-----------------------+-----------------------+
```

### 2. Intel SHA-NI Hardware Register Mapping (`sha256_shani.asm`)
```text
Bit:    127 .. 96   95 .. 64    63 .. 32    31 .. 0
       +-----------+-----------+-----------+-----------+
STATE0 |     A     |     B     |     E     |     F     |  (xmm1)
       +-----------+-----------+-----------+-----------+
STATE1 |     C     |     D     |     G     |     H     |  (xmm2)
       +-----------+-----------+-----------+-----------+
```

### 3. Side-by-Side Files
- `sha256_unopt.asm`: Baseline scalar SHA-256 loop.
- `sha256_opt.asm`: AVX2 `vpshufb` endian-swap + BMI2 `rorx` + 8-round sliding-window unroll (zero register swaps).
- `sha256_shani.asm`: Hardware SHA-NI (`sha256rnds2`, `sha256msg1`, `sha256msg2`), verified via `qemu-x86_64 -cpu max`.
- `sha256_ref.c`: Side-by-side C reference (`gcc -O3 -march=native`).
