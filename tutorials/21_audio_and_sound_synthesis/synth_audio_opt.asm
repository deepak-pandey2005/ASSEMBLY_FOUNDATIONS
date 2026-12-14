; ==============================================================================
; tutorials/21_audio_and_sound_synthesis/synth_audio_opt.asm
; Optimized Zero-Division Square-Wave 8kHz 8-Bit PCM WAV Generator (1 sys_write)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    fname:  db "sound.wav", 0
    msg_ok: db "[+] [OPT] Generated 8kHz 8-bit PCM sound.wav in 1 sys_write!", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 32
    wav_buf: resb 44 + 8000             ; 1 second @ 8kHz 8-bit mono

section .text
global _start
_start:
    lea rdi, [rel wav_buf]
    mov dword [rdi + 0],  0x46464952    ; "RIFF"
    mov dword [rdi + 4],  36 + 8000
    mov dword [rdi + 8],  0x45564157    ; "WAVE"
    mov dword [rdi + 12], 0x20746D66    ; "fmt "
    mov dword [rdi + 16], 16
    mov word  [rdi + 20], 1
    mov word  [rdi + 22], 1
    mov dword [rdi + 24], 8000
    mov dword [rdi + 28], 8000
    mov word  [rdi + 32], 1
    mov word  [rdi + 34], 8
    mov dword [rdi + 36], 0x61746164    ; "data"
    mov dword [rdi + 40], 8000
    add rdi, 44

    ; Zero-division 440Hz-approx square wave (period=18 samples)
    xor r8d, r8d                        ; phase 0..17
    mov ecx, 8000
.lp:
    mov al, 200
    mov dl, 56
    cmp r8d, 9
    cmovge eax, edx
    mov [rdi], al
    inc r8d
    xor edx, edx
    cmp r8d, 18
    cmove r8d, edx
    inc rdi
    dec ecx
    jnz .lp

    mov eax, SYS_OPEN
    lea rdi, [rel fname]
    mov esi, 577
    mov edx, 420
    syscall
    test eax, eax
    js .err
    mov r12d, eax
    WRITE_FD r12d, wav_buf, 44 + 8000
    mov eax, SYS_CLOSE
    mov edi, r12d
    syscall
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.err:
    EXIT_CODE 1
