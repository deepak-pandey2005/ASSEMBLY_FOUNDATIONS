; ==============================================================================
; projects/03_wav_audio_generator/synth_opt.asm
; Zero-Division Branchless Stereo WAV Synthesizer in Pure x86-64 Assembly
; Replaces 5 hardware DIV/IDIVs per frame with phase counters + reciprocal mul!
; ==============================================================================
; CPU EXECUTION VISUALIZATION (Branchless CMOV + Reciprocal Fixed-Point Mul)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | 1. Write 44-byte RIFF/WAVE header directly into file_buf[0..43]         |
;  |    RDI advances to &file_buf[44] (32-byte aligned .bss buffer)          |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== ZERO-DIVISION LOOP (.synth_loop) ===================+
;  |  Registers: ECX = remaining (88200..1), R8D = phase_L (0..99),          |
;  |             R9D = phase_R (0..66),      R10D = 48695 (floor(2^32/88200))|
;  |                                                                         |
;  |  Branchless Square-Wave Phase (No branch mispredictions!):              |
;  |    EAX = (R8D < 50) ? +8000 : -8000  via CMP + CMOVGE                   |
;  |    EBX = (R9D < 33) ? +6000 : -6000  via CMP + CMOVGE                   |
;  |                                                                         |
;  |  Reciprocal Envelope Scaling (Replaces 30-cycle IDIV with 3-cycle IMUL):|
;  |    RAX = (RAX * RCX * 48695) >> 32   via IMUL + IMUL + SAR 32           |
;  |    [RDI+0] = AX (Left), [RDI+2] = BX (Right), RDI += 4                  |
;  |                                                                         |
;  |  Modulo-Free Phase Wrap:                                                |
;  |    R8D++; if (R8D == 100) R8D = 0    via CMP + CMOVE (branchless!)      |
;  |    R9D++; if (R9D == 67)  R9D = 0    via CMP + CMOVE                    |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 2. Single-Buffer File Flush:                                            |
;  |    SYS_OPEN -> SYS_WRITE(file_buf, 352844 B) -> SYS_CLOSE -> EXIT(0)    |
;  +-------------------------------------------------------------------------+
;
; Byte-by-Byte 44-Byte RIFF/WAVE Header + 4-Byte Stereo Frame Layout:
;   0..3   "RIFF"        12..15 "fmt "        24..27 44100 (SampleRate)
;   4..7   ChunkSize     16..19 16 (PCM)      28..31 176400 (ByteRate)
;   8..11  "WAVE"        20..21 1 (PCM)       32..33 4 (BlockAlign)
;                        22..23 2 (Stereo)    34..35 16 (BitsPerSample)
;   36..39 "data"        40..43 Subchunk2Size (352800 B)
;   44..   [ Left_16bit (2B, LE) | Right_16bit (2B, LE) ] x 88,200 frames
; ==============================================================================

%include "../../lib/io.inc"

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
    mov ecx, TOTAL_FRAMES               ; ECX = 88,200 (zero-extends RCX)
    xor r8d, r8d                        ; R8D = phase_L = 0
    xor r9d, r9d                        ; R9D = phase_R = 0
    mov r10d, 48695                     ; R10 = floor(2^32 / 88200) -> (x * 48695) >> 32 ~= x / 88200

.synth_loop:
    ; Branchless square-wave phases:
    ; L = (phase_L < 50) ? +8000 : -8000
    mov eax, 8000                       ; EAX = +8000
    mov edx, -8000                      ; EDX = -8000
    cmp r8d, 50                         ; Compare phase_L vs 50 (sets RFLAGS)
    cmovge eax, edx                     ; Branchless select: EAX = EDX if R8D >= 50

    ; R = (phase_R < 33) ? +6000 : -6000
    mov ebx, 6000                       ; EBX = +6000
    mov esi, -6000                      ; ESI = -6000
    cmp r9d, 33                         ; Compare phase_R vs 33
    cmovge ebx, esi                     ; Branchless select: EBX = ESI if R9D >= 33

    ; Linear decay scale: (sample * remaining * 48695) >> 32
    imul rax, rcx                       ; RAX *= remaining_frames
    imul rax, r10                       ; RAX *= reciprocal(88200)
    sar  rax, 32                        ; Arithmetic shift right by 32 bits (preserves sign)
    mov  [rdi], ax                      ; Store 16-bit Left PCM sample

    imul rbx, rcx                       ; RBX *= remaining_frames
    imul rbx, r10                       ; RBX *= reciprocal(88200)
    sar  rbx, 32                        ; Arithmetic shift right by 32 bits
    mov  [rdi + 2], bx                  ; Store 16-bit Right PCM sample

    ; Advance & wrap phase counters without division
    inc r8d                             ; phase_L++
    xor edx, edx                        ; EDX = 0 (reset candidate for CMOVE)
    cmp r8d, 100                        ; Reached period 100?
    cmove r8d, edx                      ; Branchless wrap: R8D = 0 if R8D == 100

    inc r9d                             ; phase_R++
    cmp r9d, 67                         ; Reached period 67?
    cmove r9d, edx                      ; Branchless wrap: R9D = 0 if R9D == 67

    add rdi, 4                          ; Advance output cursor by 4 bytes (1 stereo frame)
    dec ecx                             ; remaining-- (updates RFLAGS.ZF)
    jnz .synth_loop                     ; Macro-fused DEC+JNZ until ECX == 0

    ; Single open -> single write (44 + 352,800 bytes) -> close
    mov eax, SYS_OPEN                   ; RAX = 2 (sys_open)
    lea rdi, [rel filename]             ; RDI = "output.wav"
    mov esi, 577                        ; O_CREAT | O_WRONLY | O_TRUNC
    mov edx, 420                        ; 0644 mode
    syscall                             ; Ring-3 -> Ring-0: returns fd in RAX
    test eax, eax                       ; Check sign bit (negative = -errno)
    js .error
    mov r12d, eax                       ; Save fd in R12D

    mov eax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov edi, r12d                       ; RDI = fd
    lea rsi, [rel file_buf]             ; RSI = contiguous header + PCM buffer
    mov edx, TOTAL_FILE                 ; RDX = 352,844 bytes
    syscall

    mov eax, SYS_CLOSE                  ; RAX = 3 (sys_close)
    mov edi, r12d
    syscall

    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0

.error:
    EXIT_CODE 1
