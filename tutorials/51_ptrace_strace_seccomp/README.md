# Module 51: Mini-Strace (`ptrace` Syscall Interceptor)

Forks a child process, attaches via `PTRACE_TRACEME`, and intercepts every syscall entry/exit via `PTRACE_SYSCALL` + `PTRACE_GETREGS`.

---

## 🔬 Byte-by-Byte Diagram & Guided Kata

```text
System V AMD64 Register & Stack Frame Layout:
  [RBP+8] Return Addr | [RBP] Saved RBP | [RBP-8..] Locals (16B aligned RSP)
```

- **Guided Kata:** Edit [`kata.asm`](kata.asm) (`Practice kata for 51_ptrace_strace_seccomp: return exit code 42 via sys_exit (60)`), compare with [`kata_solution.asm`](kata_solution.asm) & [`ref.c`](ref.c), and verify with `bash kata_test.sh`.
