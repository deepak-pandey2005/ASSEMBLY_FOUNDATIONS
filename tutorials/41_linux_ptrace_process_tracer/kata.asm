; ==============================================================================
; Kata (41_linux_ptrace_process_tracer): Practice kata for 41_linux_ptrace_process_tracer: return exit code 42 via sys_exit (60)
; ==============================================================================
;
; CPU EXECUTION VISUAL: TARGET sys_exit(42) RING-3 -> RING-0 TRANSITION
; ------------------------------------------------------------------------------
;   User Space (Ring 3)                     Kernel Space (Ring 0)
;   ┌───────────────────────────────┐       ┌──────────────────────────────────┐
;   │ 1. mov eax, 60  (zero-ext RAX)│       │ CPU hardware on `syscall`:       │
;   │    RAX = 0x00000000_0000003C  │       │   RCX <- RIP (saved return addr) │
;   │ 2. mov edi, 42  (zero-ext RDI)│──────▶│   R11 <- RFLAGS (saved flags)    │
;   │    RDI = 0x00000000_0000002A  │       │   CPL <- 0, RIP <- MSR_LSTAR     │
;   │ 3. syscall                    │       │ Kernel `sys_exit(42)` terminates │
;   └───────────────────────────────┘       │ process; never returns to Ring 3 │
;                                           └──────────────────────────────────┘
;   NOTE: Until the TODO is completed, `eax`/`edi` hold whatever values were
;   left at process entry (typically 0 from kernel ELF loader), so `syscall`
;   with `rax=0` would invoke `sys_read` instead of `sys_exit`.
; ==============================================================================

section .text                   ; ELF executable code section (mapped RX in virtual memory)
global _start                   ; Export `_start` symbol to linker (`ld`) as ELF entry point
_start:                         ; Process entry point: kernel jumps here with RSP -> argc
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall                     ; Trap Ring 3 -> Ring 0 via MSR_LSTAR (clobbers RCX, R11)
