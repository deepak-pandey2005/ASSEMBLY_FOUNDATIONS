; Kata Solution (08_debugging_with_gdb): Practice kata for 08_debugging_with_gdb: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual — GDB-Steppable Ring-3 -> Ring-0 Exit:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 60  ──> RAX = [ 0x00000000 | 0x0000003C ] (SYS_exit = 60)      │
;   │ mov edi, 42  ──> RDI = [ 0x00000000 | 0x0000002A ] (exit code = 42)     │
;   │ syscall      ──> RCX=RIP, R11=RFLAGS; CPL 3 -> CPL 0 -> _exit(42)       │
;   │ (In GDB: `b *_start`, `si`, `i r rax rdi`, `p $_exitcode`)              │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text, DWARF symbols if -g)
global _start                   ; Export ELF entry point
_start:
        mov eax, 60             ; EAX = 60 (SYS_exit); 32-bit write zeroes RAX[63:32]
    mov edi, 42                 ; EDI = 42 (arg0 = exit code); zeroes RDI[63:32]
    syscall                     ; Ring-3 -> Ring-0 trap: kernel terminates process with 42
