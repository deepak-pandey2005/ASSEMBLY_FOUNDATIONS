; Kata Solution (24_linux_signals_and_exceptions): Practice kata for 24_linux_signals_and_exceptions: return exit code 42 via sys_exit (60)
;
; CPU Execution Visual (32-bit Zero-Extension + Ring-3 -> Ring-0 sys_exit):
; ┌─────────────────────────┐    ┌─────────────────────────┐    ┌──────────────────────────┐
; │ mov eax, 60             │───>│ mov edi, 42             │───>│ syscall (Ring 3 -> 0)    │
; │ EAX = 60 (0x3C)         │    │ EDI = 42 (0x2A)         │    │ RCX <- RIP, R11 <- RFLAGS│
; │ RAX[63:32] = 0 (zeroed!)│    │ RDI[63:32] = 0 (zeroed!)│    │ RIP <- IA32_LSTAR        │
; │ 5B opcode (no REX.W)    │    │ 5B opcode (no REX.W)    │    │ sys_exit(42) terminates  │
; └─────────────────────────┘    └─────────────────────────┘    └──────────────────────────┘
section .text                               ; Place executable machine code in .text (RX) segment
global _start                               ; Export _start symbol for ELF linker (ld) entry point
_start:                                     ; Program entry point; CPU starts here in 64-bit Ring 3
        mov eax, 60                         ; RAX = 60 (sys_exit); 32-bit write zero-extends RAX[63:32] = 0
    mov edi, 42                             ; RDI = 42 (arg0 exit status); 32-bit write zero-extends RDI[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: RCX<-RIP, R11<-RFLAGS, sys_exit(42)
