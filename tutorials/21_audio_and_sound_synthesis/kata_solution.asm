; Kata Solution (21_audio_and_sound_synthesis): Practice kata for 21_audio_and_sound_synthesis: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
