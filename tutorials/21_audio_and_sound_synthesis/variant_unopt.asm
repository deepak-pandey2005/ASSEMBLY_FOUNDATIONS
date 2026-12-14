; Standardized Unoptimized Variant (21_audio_and_sound_synthesis)
%include "../../lib/io.inc"
section .text
global _start
_start:
    mov rax, 0
    mov rcx, 100000
.lp: add rax, rcx
    dec rcx
    jnz .lp
    EXIT_CODE 0
