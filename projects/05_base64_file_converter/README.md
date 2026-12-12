# Project 05: Stream-Buffered Base64 CLI File Converter (Pure x86-64 Assembly)

A command-line file encoding utility written entirely in x86-64 assembly that streams arbitrary binary files from disk and produces encoded text files with automated MIME 76-column line-wrapping.

---

## 📦 Features
- **Streaming Buffer Architecture**:
  - Processes files of any size without loading the entire file into memory at once ($4\text{ KB}$ input block buffering).
- **Exact Base64 Bit Packing**:
  - Re-aligns 24-bit triplet boundaries into 4 6-bit sextets.
  - Correct tail padding (`=` or `==`).
- **MIME Standard Line Wrapping**:
  - Automatically inserts newlines (`\r\n` or `\n`) every 76 characters per RFC 2045.
- **Zero Runtime Dependencies**:
  - Direct Linux kernel system calls: `sys_open` (2), `sys_read` (0), `sys_write` (1), `sys_close` (3).

---

## 🛠️ Build and Run

```bash
# Build binary
make

# Run test conversion
make test

# Convert your own file:
./b64encode input.dat output.b64

# Clean artifacts
make clean
```


---

## 🔬 Byte-by-Byte Diagrams & Optimization Variants

### 1. Base64 24-Bit → 4×6-Bit Packing Layout (`b64encode_opt.asm`)
```text
Input 3 Bytes:   [      b0      ][      b1      ][      b2      ]
                  765432 10 7654  3210 76 543210
                         |    |        |    |
Shuffled DWORD:  [  b1  ][  b0  ][  b2  ][  b1  ]  (via AVX2 vpshufb)
                         |              |
Output 4 Bytes:  [b0>>2 ][(b0&3)<<4|b1>>4][(b1&F)<<2|b2>>6][b2&3F ]
```

### 2. Side-by-Side Files
- `b64encode_unopt.asm`: Scalar 3-byte loop with 3 KB buffer.
- `b64encode_opt.asm`: AVX2 `vpshufb` + `vpmulhuw`/`vpmullw` + branchless ASCII LUT (24 bytes → 32 chars/iter) with 48 KB I/O buffer.
- `b64encode_ref.c`: Side-by-side C reference (`gcc -O3 -march=native`).
