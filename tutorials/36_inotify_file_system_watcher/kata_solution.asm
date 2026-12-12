; Kata Solution (36_inotify_file_system_watcher): Practice kata for 36_inotify_file_system_watcher: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
