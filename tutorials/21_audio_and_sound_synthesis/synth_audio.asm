; ==============================================================================
; Program: synth_audio.asm
; Description: Generates a genuine 44-byte RIFF/WAVE 8kHz mono audio file (sound.wav)
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <fcntl.h>
; #include <stdint.h>
; #include <unistd.h>
;
; #pragma pack(push, 1)
; struct WavHeader {
;     char     riff[4];        // "RIFF"
;     uint32_t chunk_size;     // total_size - 8
;     char     wave[4];        // "WAVE"
;     char     fmt[4];         // "fmt "
;     uint32_t subchunk1_size; // 16 for PCM
;     uint16_t audio_format;   // 1 for PCM
;     uint16_t num_channels;   // 1 for Mono
;     uint32_t sample_rate;    // 8000 Hz
;     uint32_t byte_rate;      // 8000 * 1 * 1 = 8000
;     uint16_t block_align;    // 1
;     uint16_t bits_per_sample;// 8
;     char     data[4];        // "data"
;     uint32_t subchunk2_size; // 16000
; };
; #pragma pack(pop)
;
; int main(void) {
;     // 1. Synthesize square wave (440 Hz concert pitch at 8kHz)
;     uint8_t audio_buf[16000];
;     for (int i = 0; i < 16000; i++) {
;         audio_buf[i] = (i % 18 < 9) ? 200 : 50; // Square wave
;     }
;
;     // 2. Open sound.wav and write WAV header + audio buffer
;     int fd = open("sound.wav", O_CREAT | O_WRONLY | O_TRUNC, 0644);
;     // ... write header and audio_buf ...
;     close(fd);
;     write(STDOUT_FILENO, "[+] Generated 2-second synthetic audio file: sound.wav\n", 55);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (Square-Wave PCM Synthesis & RIFF/WAVE File I/O):
; ------------------------------------------------------------------------------
;   [1] Waveform Synthesis Loop (RCX = sample index 0..15999, RDI -> audio_buf):
;       +--------------------------------------------------------------------+
;       | RDX = 0, RAX = RCX, RBX = 18                                       |
;       | [ div rbx ]  --->  RAX = RDX:RAX / 18  ;  RDX = i % 18 (0..17)     |
;       |                                                                    |
;       | cmp rdx, 9  --+-- (< 9)  --> [rdi] = 200 (High Phase:  ~440 Hz)    |
;       |               +-- (>= 9) --> [rdi] = 50  (Low Phase:   ~440 Hz)    |
;       | inc rdi ; inc rcx ; jmp .synth_loop                                |
;       +--------------------------------------------------------------------+
;
;   [2] WAV File Output (Ring-3 User -> Ring-0 Linux VFS):
;       +--------------------+   sys_open("sound.wav", O_CREAT|O_WRONLY|O_TRUNC)
;       | wav_header (44B)   | --sys_write(fd, wav_header, 44)---+
;       +--------------------+                                   |--> sound.wav
;       | audio_buf (16000B) | --sys_write(fd, audio_buf, 16000)-+    (16,044 B)
;       +--------------------+   sys_close(fd) -> sys_exit(0)
; ==============================================================================

section .data
    filename: db "sound.wav", 0

    ; 8000 samples/sec * 2 seconds = 16,000 bytes of audio data
    TOTAL_SAMPLES equ 16000
    FILE_SIZE_MINUS_8 equ 44 - 8 + TOTAL_SAMPLES

    ; 44-byte standard RIFF/WAVE Header (all multi-byte fields are Little-Endian)
    wav_header:
        db "RIFF"
        dd FILE_SIZE_MINUS_8            ; ChunkSize: Total File Size - 8
        db "WAVE"
        db "fmt "
        dd 16                           ; Subchunk1Size (16 for PCM)
        dw 1                            ; AudioFormat (1 = PCM)
        dw 1                            ; NumChannels (1 = Mono)
        dd 8000                         ; SampleRate (8000 Hz)
        dd 8000                         ; ByteRate (8000 * 1 * 1)
        dw 1                            ; BlockAlign (1 byte per sample)
        dw 8                            ; BitsPerSample (8-bit unsigned PCM)
        db "data"
        dd TOTAL_SAMPLES                ; Subchunk2Size (16,000 bytes)
    wav_hdr_len: equ $ - wav_header

    msg_done: db "[+] Generated 2-second synthetic audio file: sound.wav", 10
    len_done: equ $ - msg_done

section .bss
    fd:        resq 1                   ; 64-bit file descriptor storage
    audio_buf: resb TOTAL_SAMPLES       ; 16,000-byte 8-bit unsigned PCM sample buffer

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. SYNTHESIZE AUDIO WAVEFORM (Square Wave at ~440 Hz concert pitch A)
    ; Period = 8000 / 440 ≈ 18 samples per cycle (9 samples high, 9 samples low)
    ; C equivalent:
    ;   for (int i = 0; i < 16000; i++) {
    ;       audio_buf[i] = (i % 18 < 9) ? 200 : 50;
    ;   }
    ; --------------------------------------------------------------------------
    lea rdi, [audio_buf]                ; RDI = write cursor into audio_buf
    xor rcx, rcx                        ; RCX = sample counter i = 0

.synth_loop:
    cmp rcx, TOTAL_SAMPLES              ; Compare i against 16,000 (sets RFLAGS)
    jge .done_synth                     ; Exit loop when i >= 16,000 (signed >=)

    ; Unsigned 128-bit-by-64-bit division: (RDX:RAX) / RBX -> RAX=quotient, RDX=remainder
    mov rax, rcx                        ; Low 64 bits of dividend = i
    xor rdx, rdx                        ; High 64 bits of dividend = 0 (CRITICAL: avoids #DE/wrong result)
    mov rbx, 18                         ; Divisor = 18 samples/period
    div rbx                             ; RAX = i / 18, RDX = i % 18 (0..17)

    cmp rdx, 9                          ; Compare phase (i % 18) with half-period (9)
    jl .wave_high                       ; Branch if phase < 9 (first half of square wave)

.wave_low:
    mov byte [rdi], 50                  ; Store 8-bit unsigned PCM low amplitude (50)
    jmp .sample_written                 ; Skip high-phase store

.wave_high:
    mov byte [rdi], 200                 ; Store 8-bit unsigned PCM high amplitude (200)

.sample_written:
    inc rdi                             ; Advance audio_buf pointer by 1 byte
    inc rcx                             ; i++
    jmp .synth_loop                     ; Next sample

.done_synth:
    ; --------------------------------------------------------------------------
    ; 2. CREATE AND WRITE sound.wav
    ; C equivalent: int fd = open("sound.wav", O_CREAT|O_WRONLY|O_TRUNC, 0644);
    ; --------------------------------------------------------------------------
    mov rax, 2                          ; RAX = 2 (sys_open)
    lea rdi, [filename]                 ; RDI = "sound.wav"
    mov rsi, 577                        ; RSI = O_CREAT(64) | O_WRONLY(1) | O_TRUNC(512) = 577
    mov rdx, 0644o                      ; RDX = file permissions rw-r--r-- (octal 0644)
    syscall                             ; Ring-3 -> Ring-0; returns fd in RAX (or -errno)

    cmp rax, 0                          ; Check if open() returned < 0
    jl .error                           ; Branch on error
    mov [fd], rax                       ; Save fd in BSS

    ; --------------------------------------------------------------------------
    ; 3. WRITE 44-BYTE WAV HEADER
    ; C equivalent: write(fd, &wav_header, 44);
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, [fd]                       ; RDI = fd
    lea rsi, [wav_header]               ; RSI = 44-byte RIFF/WAVE header
    mov rdx, wav_hdr_len                ; RDX = 44
    syscall                             ; Ring-3 -> Ring-0

    ; --------------------------------------------------------------------------
    ; 4. WRITE 16,000 SAMPLES OF AUDIO DATA
    ; C equivalent: write(fd, audio_buf, 16000);
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, [fd]                       ; RDI = fd
    lea rsi, [audio_buf]                ; RSI = 16,000-byte sample buffer
    mov rdx, TOTAL_SAMPLES              ; RDX = 16000
    syscall                             ; Ring-3 -> Ring-0

    ; Close file descriptor
    mov rax, 3                          ; RAX = 3 (sys_close)
    mov rdi, [fd]                       ; RDI = fd
    syscall                             ; Release kernel file handle

    ; Print success banner to stdout
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_done]                 ; RSI = message pointer
    mov rdx, len_done                   ; RDX = message length
    syscall                             ; Ring-3 -> Ring-0

    ; Exit cleanly
    mov rax, 60                         ; RAX = 60 (sys_exit)
    xor rdi, rdi                        ; RDI = 0
    syscall                             ; Terminate process

.error:
    mov rax, 60                         ; RAX = 60 (sys_exit)
    mov rdi, 1                          ; RDI = 1 (error code)
    syscall                             ; Terminate process
