; Kata Solution (37_kernel_hardware_performance_counters): Practice kata for 37_kernel_hardware_performance_counters: return exit code 42 via sys_exit (60)
;
; CPU EXECUTION FLOW (Ring 3 -> Ring 0 sys_exit):
;   ┌────────────────────────────────────────────────────────────────┐
;   │ User Space (Ring 3)                                            │
;   │  mov eax, 60  ──> EAX=60, RAX[63:32]=0 (32-bit zero-extension) │
;   │  mov edi, 42  ──> EDI=42, RDI[63:32]=0 (32-bit zero-extension) │
;   │  syscall      ──> RIP->RCX, RFLAGS->R11, CPL 3 -> CPL 0        │
;   └────────────────────────────┬───────────────────────────────────┘
;                                v
;   ┌────────────────────────────────────────────────────────────────┐
;   │ Kernel Space (Ring 0)                                          │
;   │  sys_exit(error_code = RDI = 42) -> process exits with 42      │
;   └────────────────────────────────────────────────────────────────┘
;
section .text                               ; Executable code segment (RX)
global _start                               ; Export entry symbol to ELF linker
_start:
        mov eax, 60                         ; RAX = 60 (SYS_exit); 32-bit write clears upper 32 bits
    mov edi, 42                             ; RDI = 42 (exit status); 32-bit write clears upper 32 bits
    syscall                                 ; Trap to kernel; clobbers RCX & R11, never returns
