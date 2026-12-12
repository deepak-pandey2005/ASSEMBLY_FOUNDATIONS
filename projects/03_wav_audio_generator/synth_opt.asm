; ==============================================================================
; projects/03_wav_audio_generator/synth_opt.asm
; Zero-Division Branchless Stereo WAV Synthesizer in Pure x86-64 Assembly
; Replaces 5 hardware DIV/IDIVs per frame with phase counters + reciprocal mul!
; ==============================================================================
; Byte-by-Byte 44-Byte RIFF/WAVE Header + 4-Byte Stereo Frame Layout:
;   0..3   "RIFF"        12..15 "fmt "        24..27 44100 (SampleRate)
;   4..7   ChunkSize     16..19 16 (PCM)      28..31 176400 (ByteRate)
;   8..11  "WAVE"        20..21 1 (PCM)       32..33 4 (BlockAlign)
;                        22..23 2 (Stereo)    34..35 16 (BitsPerSample)
;   36..39 "data"        40..43 Subchunk2Size (352800 B)
;   44..   [ Left_16bit (2B, LE) | Right_16bit (2B, LE) ] x 88,200 frames
; ==============================================================================

%include "../common/io_helpers.inc"

section .data
    filename: db "output.wav", 0

    TOTAL_FRAMES   equ 88200
    TOTAL_PCM_DATA equ TOTAL_FRAMES * 4
    FILE_SIZE_SUB8 equ 44 - 8 + TOTAL_PCM_DATA
    TOTAL_FILE     equ 44 + TOTAL_PCM_DATA

    msg_done: db "[+] [OPT] Generated 44.1kHz 16-bit Stereo WAV: output.wav", 10
    len_done: equ $ - msg_done

section .bss
    alignb 32
    file_buf: resb TOTAL_FILE

section .text
global _start

_start:
    ; Populate 44-byte RIFF/WAVE header directly at file_buf[0..43]
    lea rdi, [rel file_buf]
    mov dword [rdi + 0],  0x46464952    ; "RIFF"
    mov dword [rdi + 4],  FILE_SIZE_SUB8
    mov dword [rdi + 8],  0x45564157    ; "WAVE"
    mov dword [rdi + 12], 0x20746D66    ; "fmt "
    mov dword [rdi + 16], 16
    mov word  [rdi + 20], 1             ; PCM
    mov word  [rdi + 22], 2             ; Stereo
    mov dword [rdi + 24], 44100
    mov dword [rdi + 28], 176400
    mov word  [rdi + 32], 4
    mov word  [rdi + 34], 16
    mov dword [rdi + 36], 0x61746164    ; "data"
    mov dword [rdi + 40], TOTAL_PCM_DATA
    add rdi, 44                         ; rdi -> PCM frames

    ; Zero-division synthesis loop:
    ;   r8d  = phase_L (0..99)
    ;   r9d  = phase_R (0..66)
    ;   rcx  = remaining frames (88200 down to 1)
    ;   r10  = fixed-point reciprocal of 88200: floor(2^32 / 88200) = 48695
    mov ecx, TOTAL_FRAMES
    xor r8d, r8d
    xor r9d, r9d
    mov r10d, 48695                     ; (x * 48695) >> 32 ≈ x / 88200

.synth_loop:
    ; Branchless square-wave phases:
    ; L = (phase_L < 50) ? +8000 : -8000
    mov eax, 8000
    mov edx, -8000
    cmp r8d, 50
    cmovge eax, edx

    ; R = (phase_R < 33) ? +6000 : -6000
    mov ebx, 6000
    mov esi, -6000
    cmp r9d, 33
    cmovge ebx, esi

    ; Linear decay scale: (sample * remaining * 48695) >> 32
    imul rax, rcx
    imul rax, r10
    sar  rax, 32
    mov  [rdi], ax

    imul rbx, rcx
    imul rbx, r10
    sar  rbx, 32
    mov  [rdi + 2], bx

    ; Advance & wrap phase counters without division
    inc r8d
    xor edx, edx
    cmp r8d, 100
    cmove r8d, edx

    inc r9d
    cmp r9d, 67
    cmove r9d, edx

    add rdi, 4
    dec ecx
    jnz .synth_loop

    ; Single open -> single write (44 + 352,800 bytes) -> close
    mov eax, SYS_OPEN
    lea rdi, [rel filename]
    mov esi, 577
    mov edx, 420
    syscall
    test eax, eax
    js .error
    mov r12d, eax

    mov eax, SYS_WRITE
    mov edi, r12d
    lea rsi, [rel file_buf]
    mov edx, TOTAL_FILE
    syscall

    mov eax, SYS_CLOSE
    mov edi, r12d
    syscall

    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0

.error:
    EXIT_CODE 1
