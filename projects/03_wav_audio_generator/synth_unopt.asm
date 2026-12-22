; ==============================================================================
; Project: synth_unopt.asm
; Description: 16-bit stereo PCM audio synthesizer with decay envelope in pure assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU EXECUTION VISUALIZATION (PCM Synthesis Loop & RIFF/WAVE File I/O)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | _start: RDI = &pcm_buffer[0], RCX = 0 (frame index 0..88199)            |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== SYNTHESIS LOOP (.synth_loop) =======================+
;  |  1. Envelope: R8 = (14000 * (88200 - RCX)) / 88200  (unsigned DIV RBX)  |
;  |  2. Left Ch:  RDX = RCX % 100 (DIV RBX=100) -> R9W = (RDX<50)?+8000:-8000|
;  |  3. Right Ch: RDX = RCX % 67  (DIV RBX=67)  -> R10W= (RDX<33)?+6000:-6000|
;  |  4. Scale:    MOVSX EAX, R9W -> IMUL EAX, R8D -> CDQ -> IDIV 14000      |
;  |               [RDI+0] = AX (Left 16-bit), [RDI+2] = AX (Right 16-bit)   |
;  |  5. Advance:  RDI += 4 bytes (1 stereo frame), RCX++                    |
;  +=========================================================================+
;                                      | (RCX == 88200)
;                                      v
;  +-------------------------------------------------------------------------+
;  | Ring-3 -> Ring-0 File I/O:                                              |
;  |   SYS_OPEN(2, "output.wav", O_CREAT|O_WRONLY|O_TRUNC, 0644) -> [fd]     |
;  |   SYS_WRITE(1, [fd], wav_header, 44)                                    |
;  |   SYS_WRITE(1, [fd], pcm_buffer, 352800)                                |
;  |   SYS_CLOSE(3, [fd]) -> SYS_WRITE(stdout) -> SYS_EXIT(60, 0)            |
;  +-------------------------------------------------------------------------+
;

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <fcntl.h>
; #include <unistd.h>
; #include <stdint.h>
;
; #define SAMPLE_RATE    44100
; #define DURATION_SEC   2
; #define TOTAL_FRAMES   (SAMPLE_RATE * DURATION_SEC) // 88200 frames
; #define TOTAL_PCM_DATA (TOTAL_FRAMES * 4)           // 2 channels * 16-bit = 4 bytes/frame
;
; int main(void) {
;     int16_t pcm_buffer[TOTAL_FRAMES * 2]; // interleaved [L0, R0, L1, R1, ...]
;
;     for (int i = 0; i < TOTAL_FRAMES; i++) {
;         // Calculate linear decay envelope
;         int amp = 16000 * (TOTAL_FRAMES - i) / TOTAL_FRAMES;
;
;         // Channel 1 (Left): ~441 Hz square wave (period = 100 samples)
;         int16_t left = ((i % 100) < 50) ? (int16_t)amp : (int16_t)(-amp);
;
;         // Channel 2 (Right): ~658 Hz perfect fifth harmony (period = 67 samples)
;         int16_t right = ((i % 67) < 33) ? (int16_t)amp : (int16_t)(-amp);
;
;         pcm_buffer[i * 2 + 0] = left;
;         pcm_buffer[i * 2 + 1] = right;
;     }
;
;     // Write standard RIFF/WAVE header followed by PCM audio data
;     int fd = open("output.wav", O_CREAT | O_WRONLY | O_TRUNC, 0644);
;     write(fd, &wav_header, 44);
;     write(fd, pcm_buffer, TOTAL_PCM_DATA);
;     close(fd);
;     _exit(0);
; }
; ==============================================================================

section .data
    filename: db "output.wav", 0

    ; Audio Specifications:
    ; Sample Rate = 44100 Hz, Channels = 2 (Stereo), Bits = 16 (Signed PCM)
    ; Duration = 2 seconds -> Total Frames = 88200
    ; 1 Frame = 2 channels * 2 bytes = 4 bytes
    TOTAL_FRAMES   equ 88200
    TOTAL_PCM_DATA equ TOTAL_FRAMES * 4
    FILE_SIZE_SUB8 equ 44 - 8 + TOTAL_PCM_DATA

    align 4
    wav_header:
        db "RIFF"
        dd FILE_SIZE_SUB8               ; Total Size - 8
        db "WAVE"
        db "fmt "
        dd 16                           ; Subchunk1Size (16 for PCM)
        dw 1                            ; Format: PCM
        dw 2                            ; NumChannels: 2 (Stereo)
        dd 44100                        ; SampleRate
        dd 176400                       ; ByteRate: 44100 * 2 * 2
        dw 4                            ; BlockAlign: 4 bytes per frame
        dw 16                           ; BitsPerSample: 16-bit
        db "data"
        dd TOTAL_PCM_DATA               ; Subchunk2Size: Total PCM bytes
    wav_hdr_len equ $ - wav_header

    msg_done: db "[+] Generated 44.1kHz 16-bit Stereo WAV file: output.wav", 10
    len_done: equ $ - msg_done

section .bss
    fd:        resq 1
    pcm_buffer:resb TOTAL_PCM_DATA

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. GENERATE SYNTHESIZED AUDIO SAMPLES
    ; Channel 1 (Left): ~440 Hz (Period ~100 samples)
    ; Channel 2 (Right): ~660 Hz (Period ~67 samples, Perfect Fifth harmony)
    ; Envelope: Exponential amplitude decay over 88,200 samples
    ; --------------------------------------------------------------------------
    lea rdi, [pcm_buffer]
    xor rcx, rcx                        ; frame index = 0

.synth_loop:
    cmp rcx, TOTAL_FRAMES               ; Compare frame index vs 88,200 (updates RFLAGS)
    jge .done_synth                     ; Exit loop when RCX >= 88,200

    ; Calculate linear decay factor: amp = 16000 * (TOTAL_FRAMES - rcx) / TOTAL_FRAMES
    mov rax, TOTAL_FRAMES               ; RAX = 88,200
    sub rax, rcx                        ; RAX = remaining frames
    imul rax, 14000                     ; RAX = remaining * 14000 (signed 64-bit imul)
    xor rdx, rdx                        ; Clear RDX for 128-bit dividend RDX:RAX
    mov rbx, TOTAL_FRAMES               ; RBX = divisor (88,200)
    div rbx                             ; Unsigned RDX:RAX / RBX -> RAX = amp (0..14000)
    mov r8, rax                         ; R8 = envelope amplitude

    ; Left Channel: 440 Hz Square Wave (Period = 100)
    mov rax, rcx                        ; RAX = frame index
    xor rdx, rdx                        ; Clear RDX before DIV
    mov rbx, 100                        ; Period = 100 samples
    div rbx                             ; RDX = frame % 100
    cmp rdx, 50                         ; First half of duty cycle?
    jl .left_high
    mov r9w, -8000                      ; Negative phase (16-bit signed)
    jmp .compute_right
.left_high:
    mov r9w, 8000                       ; Positive phase (16-bit signed)

.compute_right:
    ; Right Channel: 660 Hz (Period = 67)
    mov rax, rcx
    xor rdx, rdx
    mov rbx, 67                         ; Period = 67 samples
    div rbx                             ; RDX = frame % 67
    cmp rdx, 33                         ; First half of duty cycle?
    jl .right_high
    mov r10w, -6000
    jmp .store_frame
.right_high:
    mov r10w, 6000

.store_frame:
    ; Scale with envelope decay: sample = (phase * amp) / 14000
    movsx eax, r9w                      ; Sign-extend 16-bit R9W into 32-bit EAX
    imul eax, r8d                       ; EAX = phase * amp (32-bit signed)
    cdq                                 ; Sign-extend EAX into EDX:EAX for signed IDIV
    mov ebx, 14000                      ; Divisor = 14000 (zero-extends RBX)
    idiv ebx                            ; Signed EDX:EAX / EBX -> EAX = scaled sample
    mov [rdi], ax                       ; Store 16-bit Left channel PCM sample

    movsx eax, r10w                     ; Sign-extend 16-bit R10W into 32-bit EAX
    imul eax, r8d
    cdq                                 ; Sign-extend EAX into EDX:EAX
    mov ebx, 14000
    idiv ebx
    mov [rdi + 2], ax                   ; Store 16-bit Right channel PCM sample

    add rdi, 4                          ; Advance pointer by 1 stereo frame (4 bytes)
    inc rcx                             ; frame++
    jmp .synth_loop

.done_synth:
    ; --------------------------------------------------------------------------
    ; 2. WRITE WAV FILE TO DISK: sys_open("output.wav", O_CREAT|O_WRONLY|O_TRUNC, 0644)
    ; --------------------------------------------------------------------------
    mov rax, 2                          ; RAX = 2 (Linux sys_open)
    lea rdi, [filename]                 ; RDI = "output.wav"
    mov rsi, 577                        ; RSI = O_CREAT(64)|O_WRONLY(1)|O_TRUNC(512) = 577
    mov rdx, 420                        ; RDX = 0644 octal = 420 decimal
    syscall                             ; Ring-3 -> Ring-0: open/create file, RAX = fd

    cmp rax, 0                          ; Negative return = -errno
    jl .error
    mov [fd], rax                       ; Save file descriptor

    ; Write Header
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, [fd]
    lea rsi, [wav_header]               ; 44-byte RIFF/WAVE header
    mov rdx, wav_hdr_len
    syscall

    ; Write Audio Buffer
    mov rax, 1                          ; sys_write
    mov rdi, [fd]
    lea rsi, [pcm_buffer]               ; 352,800 bytes of interleaved 16-bit stereo PCM
    mov rdx, TOTAL_PCM_DATA
    syscall

    ; Close File
    mov rax, 3                          ; RAX = 3 (sys_close)
    mov rdi, [fd]
    syscall

    ; Print Done
    mov rax, 1                          ; sys_write
    mov rdi, 1                          ; stdout
    lea rsi, [msg_done]
    mov rdx, len_done
    syscall

    ; Clean Exit
    mov rax, 60                         ; sys_exit
    xor rdi, rdi                        ; exit code 0
    syscall

.error:
    mov rax, 60
    mov rdi, 1
    syscall
