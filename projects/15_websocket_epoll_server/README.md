# Project 15: RFC 6455 WebSocket Frame Parser & AVX2 Unmasker

Parses RFC 6455 WebSocket frames and unmasks client payloads at 32 bytes/cycle using `vpbroadcastd` + `vpxor`.

## Byte-by-Byte RFC 6455 WebSocket Frame Header
```text
Byte 0                 Byte 1                 Bytes 2..5         Bytes 6..N
+----+-----+--------+  +------+------------+  +----------------+----------------+
|FIN | RSV | Opcode |  | MASK | PayloadLen |  | Masking-Key    | Masked Payload |
|(1b)|(3b) | (4b)   |  | (1b) | (7b)       |  | (4 bytes)      | (XOR key[i%4]) |
+----+-----+--------+  +------+------------+  +----------------+----------------+
```
