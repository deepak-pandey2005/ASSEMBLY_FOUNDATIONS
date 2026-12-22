; Kata Solution (12_framebuffer_and_graphics): Practice kata for 12_framebuffer_and_graphics: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual — Ring-3 -> Ring-0 Syscall Exit:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 60  ──> RAX = [ 0x00000000 | 0x0000003C ] (SYS_exit = 60)      │
;   │ mov edi, 42  ──> RDI = [ 0x00000000 | 0x0000002A ] (exit status = 42)   │
;   │ syscall      ──> RCX=RIP, R11=RFLAGS; CPL 3 -> CPL 0 -> _exit(42)       │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
        mov eax, 60             ; EAX = 60 (SYS_exit); 32-bit write zeroes RAX[63:32]
    mov edi, 42                 ; EDI = 42 (arg0 = exit code); zeroes RDI[63:32]
    syscall                     ; Ring-3 -> Ring-0 trap: kernel terminates process with 42
