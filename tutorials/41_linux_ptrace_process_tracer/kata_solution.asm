; Kata Solution (41_linux_ptrace_process_tracer): Practice kata for 41_linux_ptrace_process_tracer: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
