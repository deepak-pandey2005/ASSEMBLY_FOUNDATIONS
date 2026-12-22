; Kata Solution (23_cpu_telemetry_and_benchmarking): Read RDTSC timestamp and verify non-zero
;
; CPU Execution Visual (RDTSC 64-bit Reassembly -> Test -> Exit Code 1):
; ┌─────────────────────────────────────────┐
; │ rdtsc (Read Time-Stamp Counter)         │
; │   EDX = TSC[63:32]  (RDX[63:32] = 0)    │
; │   EAX = TSC[31:0]   (RAX[63:32] = 0)    │
; └───────────┬─────────────────┬───────────┘
;             │ shl rdx, 32     │
;             v                 v
; ┌─────────────────────────────────────────┐   test rax,rax   setnz dil   movzx edi,dil
; │ or rax, rdx -> RAX = [TSC_hi | TSC_lo]  │──> (ZF = 0) ───> (DIL = 1) ─> (RDI = 1) ─> sys_exit(1)
; └─────────────────────────────────────────┘
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    rdtsc                                   ; Read 64-bit TSC into EDX:EAX (upper 32 bits of RDX/RAX zeroed)
    shl rdx, 32                             ; Shift high 32 bits of TSC into RDX[63:32]; updates CF/ZF/SF/PF
    or rax, rdx                             ; Combine RAX = (TSC_hi << 32) | TSC_lo; clears OF/CF, sets ZF/SF
    test rax, rax                           ; Nondestructive AND; clears ZF since 64-bit TSC > 0
    setnz dil                               ; Branchless conditional set: DIL = 1 when ZF == 0
    movzx edi, dil                          ; Zero-extend DIL to 32-bit EDI (also clears RDI[63:32])
    mov eax, 60                             ; RAX = 60 (sys_exit); 32-bit write zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: sys_exit(1)
