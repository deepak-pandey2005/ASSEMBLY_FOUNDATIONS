; Kata (37_kernel_hardware_performance_counters): Practice kata for 37_kernel_hardware_performance_counters: return exit code 42 via sys_exit (60)
;
; CPU EXECUTION FLOW (Ring 3 -> Ring 0 sys_exit):
;   ┌──────────────────────────────────────┐
;   │ User Space (Ring 3)                  │
;   │  _start:                             │
;   │   [TODO] mov eax, 60  ; RAX = 60     │
;   │   [TODO] mov edi, 42  ; RDI = 42     │
;   │   syscall ───────────────────────────┼──> Kernel Space (Ring 0)
;   └──────────────────────────────────────┘     sys_exit(status = RDI = 42)
;     * syscall saves RIP->RCX, RFLAGS->R11       Terminates process with code 42
;
section .text                               ; Executable code segment (RX)
global _start                               ; Export entry symbol to ELF linker
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall                                 ; Ring-3 -> Ring-0 trap: RAX=syscall#, RDI=arg0
