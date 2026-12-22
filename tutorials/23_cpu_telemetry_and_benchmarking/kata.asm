; Kata (23_cpu_telemetry_and_benchmarking): Read RDTSC timestamp and verify non-zero
;
; CPU Execution Visual (64-bit TSC Assembly & Boolean Normalization):
; ┌───────────────────────────────────────────────────────────────────────────┐
; │ [TODO] rdtsc:      EDX[31:0] = TSC[63:32], EAX[31:0] = TSC[31:0]          │
; │ [TODO] shl rdx,32; or rax,rdx  --> RAX[63:0] = full 64-bit TSC            │
; ├───────────────────────────────────────────────────────────────────────────┤
; │ test rax, rax      ──> RAX & RAX (no write), sets ZF=1 if RAX==0 else 0   │
; │ setnz dil          ──> DIL (RDI[7:0]) = !ZF (1 if non-zero, 0 if zero)    │
; │ movzx edi, dil     ──> EDI = zero-extended DIL, RDI[63:32] = 0            │
; │ mov eax, 60; syscall -> Ring 3 -> Ring 0 sys_exit(EDI)                    │
; └───────────────────────────────────────────────────────────────────────────┘
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    ; TODO: rdtsc -> shl rdx, 32 -> or rax, rdx
    test rax, rax                           ; Compute RAX & RAX; updates ZF/SF/PF without modifying RAX
    setnz dil                               ; Set low byte DIL = 1 if ZF == 0 (non-zero), else 0
    movzx edi, dil                          ; Zero-extend 8-bit DIL to 32-bit EDI (and 64-bit RDI)
    mov eax, 60                             ; RAX = 60 (sys_exit); 32-bit write zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: sys_exit(RDI)
