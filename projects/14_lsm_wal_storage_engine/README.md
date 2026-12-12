# Project 14: Persistent Write-Ahead Log (WAL) Storage Engine

Append-only `fsync`-durable key-value WAL engine with hardware **SSE4.2 `crc32`** integrity verification and **AVX2** reverse-scan lookup.

## Byte-by-Byte 64-Byte WAL Record Format
```text
 0..3 (4B)          4..31 (28B)                 32..63 (32B)
+------------------+---------------------------+-------------------------------+
| CRC32C Checksum  | Key (null-padded, 28 B)   | Value (null-padded, 32 B)     |
+------------------+---------------------------+-------------------------------+
```
