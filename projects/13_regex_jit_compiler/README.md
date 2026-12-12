# Project 13: Regex/Pattern Native x86-64 JIT Compiler

Compiles pattern literals and `.` wildcards directly into executable x86-64 machine code inside an `RWX` `mmap` page, backpatching `rel8` conditional jumps.

## Byte-by-Byte Emitted Machine Code (`regex_jit_opt.asm`)
```text
Literal 'c' : [80 3F c] [75 rel8] [48 FF C7]   (cmp byte [rdi],c; jne fail; inc rdi)
Wildcard '.': [80 3F 00][74 rel8] [48 FF C7]   (cmp byte [rdi],0; je fail;  inc rdi)
Return True : [B8 01 00 00 00] [C3]            (mov eax, 1; ret)
Return False: [31 C0] [C3]                     (xor eax, eax; ret)
```
