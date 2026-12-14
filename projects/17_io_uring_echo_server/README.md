# Project 17: High-Throughput `io_uring` / `epoll` Echo Server

Probes `sys_io_uring_setup` (425) and falls back cleanly to non-blocking `epoll` (`accept4(..., SOCK_NONBLOCK)`) in restricted containers/sandboxes, echoing TCP payloads on port `8082`.

## Byte-by-Byte `io_uring_sqe` (64B) & `io_uring_cqe` (16B)
```text
SQE (64B): [0] opcode | [1] flags | [4..7] fd | [8..15] off | [16..23] addr | [24..27] len
CQE (16B): [0..7] user_data | [8..11] res | [12..15] flags
```
