; Kata (08_debugging_with_gdb): Practice kata for 08_debugging_with_gdb: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual — GDB-Steppable Exit Stub:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [TODO: mov edi, 42; mov eax, 60] ──> RDI = 42, RAX = 60 (upper 32b=0)   │
;   │        │                                                                │
;   │        ▼  syscall (Ring-3 -> Ring-0 kernel trap: _exit(42))             │
;   │ Inspect in GDB: `b *_start`, `si`, `i r rax rdi`                        │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (compiled with -g -F dwarf)
global _start                   ; Export entry point for ELF linker
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: reads RAX and RDI
