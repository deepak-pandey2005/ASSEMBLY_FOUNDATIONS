# Module 50: UEFI 64-Bit PE32+ EFI Bootloader (`BOOTX64.EFI`)

Handcrafts a legal **PE32+ (`0x020B`) `EFI_APPLICATION`** binary in pure `nasm -f bin` (no linker), invoking `EFI_SYSTEM_TABLE->ConOut->OutputString` under the Microsoft x64 UEFI ABI (`RCX`, `RDX`).

---

## 🔬 Byte-by-Byte Diagram & Guided Kata

```text
System V AMD64 Register & Stack Frame Layout:
  [RBP+8] Return Addr | [RBP] Saved RBP | [RBP-8..] Locals (16B aligned RSP)
```

- **Guided Kata:** Edit [`kata.asm`](kata.asm) (`Practice kata for 50_uefi_pe32plus_bootloader: return exit code 42 via sys_exit (60)`), compare with [`kata_solution.asm`](kata_solution.asm) & [`ref.c`](ref.c), and verify with `bash kata_test.sh`.
