; Kata (41_linux_ptrace_process_tracer): Practice kata for 41_linux_ptrace_process_tracer: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
