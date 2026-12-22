# Project 27: User-Space Cooperative Fiber Runtime (`swapcontext`)

Zero-libc M:N user-space coroutine scheduler in pure x86-64 NASM assembly (`fiber_rt_opt.asm`) paired with a libc POSIX `ucontext.h` reference (`fiber_rt_ref.c`).

## Why Pure Assembly Beats `ucontext`
- `glibc`'s `swapcontext()` issues a `rt_sigprocmask` syscall on every context switch, trapping Ring 3 → Ring 0 twice per yield.
- Our assembly `fiber_swap(old_ctx, new_ctx)` saves/restores only the System V callee-saved registers (`rbx`, `rbp`, `r12`–`r15`, `rsp`, `rip`) in **user space with zero syscalls**—running 100,000 yields orders of magnitude faster.

## Build & Verify
```bash
make test
make bench
```
