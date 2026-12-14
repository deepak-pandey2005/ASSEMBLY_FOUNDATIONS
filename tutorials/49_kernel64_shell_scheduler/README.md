# Module 49: 64-Bit Long-Mode Kernel Shell & Context-Switch Scheduler

Boots a 64-bit Long-Mode kernel in QEMU, initializes COM1 UART + PIT Timer, and performs a full callee-saved register context switch (`Task A <-> Task B`).

---

## 🔬 Byte-by-Byte Diagram & Guided Kata

```text
System V AMD64 Register & Stack Frame Layout:
  [RBP+8] Return Addr | [RBP] Saved RBP | [RBP-8..] Locals (16B aligned RSP)
```

- **Guided Kata:** Edit [`kata.asm`](kata.asm) (`Practice kata for 49_kernel64_shell_scheduler: return exit code 42 via sys_exit (60)`), compare with [`kata_solution.asm`](kata_solution.asm) & [`ref.c`](ref.c), and verify with `bash kata_test.sh`.
