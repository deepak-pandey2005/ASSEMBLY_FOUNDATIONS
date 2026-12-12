# Module 45: eBPF & Seccomp-BPF Bytecode Encoding

Builds and executes a 64-bit eBPF bytecode program (`mov64 r0, 20; add64 r0, 22; exit`) using compile-time packed 64-bit instruction words and an in-process eBPF VM.

## Byte-by-Byte 64-Bit eBPF Instruction Format (8 Bytes)
```text
Byte 0       Byte 1             Bytes 2..3        Bytes 4..7
+------------+------------------+-----------------+-------------------------+
| opcode(8b) | src(4b) | dst(4b)| offset (int16)  | immediate (int32)       |
+------------+------------------+-----------------+-------------------------+
```
