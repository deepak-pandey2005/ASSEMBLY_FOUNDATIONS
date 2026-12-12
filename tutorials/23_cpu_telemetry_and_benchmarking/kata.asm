; Kata (23_cpu_telemetry_and_benchmarking): Read RDTSC timestamp and verify non-zero
section .text
global _start
_start:
    ; TODO: rdtsc -> shl rdx, 32 -> or rax, rdx
    test rax, rax
    setnz dil
    movzx edi, dil
    mov eax, 60
    syscall
