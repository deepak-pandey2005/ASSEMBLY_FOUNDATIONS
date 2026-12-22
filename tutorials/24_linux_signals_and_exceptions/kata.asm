; Kata (24_linux_signals_and_exceptions): Practice kata for 24_linux_signals_and_exceptions: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual (Starter Skeleton -> Ring-3 to Ring-0 Syscall):
; ┌───────────────────────────────────────────────────────────────────────────┐
; │ 1. User-space (Ring 3) Entry: _start                                      │
; │    [TODO] Missing: mov eax, 60  (RAX[63:0] = 0x000000000000003C)          │
; │    [TODO] Missing: mov edi, 42  (RDI[63:0] = 0x000000000000002A)          │
; ├───────────────────────────────────────────────────────────────────────────┤
; │ 2. syscall instruction (Ring 3 -> Ring 0 transition):                     │
; │    RCX <- RIP (saved return address), R11 <- RFLAGS, CPL: 3 -> 0          │
; │    RIP <- IA32_LSTAR MSR (Linux kernel entry_SYSCALL_64)                  │
; │    Kernel reads RAX (syscall #) & RDI (arg0) -> sys_exit(status)          │
; └───────────────────────────────────────────────────────────────────────────┘
section .text                               ; Place executable machine code in .text (RX) segment
global _start                               ; Export _start symbol for ELF linker (ld) entry point
_start:                                     ; Program entry point; CPU starts here in 64-bit Ring 3
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall                                 ; Trap Ring 3 -> Ring 0: RCX<-RIP, R11<-RFLAGS, RIP<-IA32_LSTAR
