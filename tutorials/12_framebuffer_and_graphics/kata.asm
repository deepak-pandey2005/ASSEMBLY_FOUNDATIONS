; Kata (12_framebuffer_and_graphics): Practice kata for 12_framebuffer_and_graphics: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual — Minimal Exit Stub:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [TODO: mov edi, 42; mov eax, 60] ──> RDI = 42, RAX = 60 (upper 32b=0)   │
;   │        │                                                                │
;   │        ▼  syscall (Ring-3 -> Ring-0 trap: _exit(42))                    │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: reads RAX and RDI
