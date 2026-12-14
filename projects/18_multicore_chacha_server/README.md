# Project 18: Multi-Core `SO_REUSEPORT` `sys_clone` + ChaCha20 `epoll` Server

Spawns worker threads via raw `sys_clone`, binds per-worker `SO_REUSEPORT` non-blocking `epoll` sockets on port `8083`, and encrypts/decrypts payloads using **RFC 8439 SIMD ChaCha20**.
