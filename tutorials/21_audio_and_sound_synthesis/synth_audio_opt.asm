; ==============================================================================
; tutorials/21_audio_and_sound_synthesis/synth_audio_opt.asm
; Optimized Zero-Division Square-Wave 8kHz 8-Bit PCM WAV Generator (1 sys_write)
; ==============================================================================
;
; CPU EXECUTION VISUAL (Branchless CMOV Synthesis & Single-Syscall Contiguous Buffer):
; ------------------------------------------------------------------------------
;   Contiguous 32B-aligned BSS buffer [wav_buf]:
;   +----------------------------------+---------------------------------------+
;   | Bytes 0..43: RIFF/WAVE Header    | Bytes 44..8043: 8000 PCM Samples      |
;   +----------------------------------+---------------------------------------+
;     Written in-place via DWORD/WORD    Written by branchless .lp loop:
;     immediate stores (no .data copy)   NO 'div' (~25 cycles) & NO branch!
;
;   Branchless Phase & Amplitude Pipeline (per sample):
;     R8D = phase (0..17), ECX = 8000 -> 1
;     AL = 200, DL = 56
;     [ cmp r8d, 9 ] --> [ cmovge eax, edx ]  (selects 200 or 56 in 1 cycle)
;     [ mov [rdi], al ]
;     [ inc r8d ] -> [ cmp r8d, 18 ] -> [ cmove r8d, edx(=0) ] (wrap 18 -> 0)
;     [ inc rdi ] -> [ dec ecx / jnz .lp ]    (macro-op fused loop)
;
;   Single Syscall Output:
;     sys_open -> 1x sys_write(fd, wav_buf, 8044) -> sys_close -> sys_exit(0)
; ==============================================================================
%include "../../lib/io.inc"

section .data
    fname:  db "sound.wav", 0
    msg_ok: db "[+] [OPT] Generated 8kHz 8-bit PCM sound.wav in 1 sys_write!", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 32                           ; 32-byte alignment for optimal cache-line writes
    wav_buf: resb 44 + 8000             ; Contiguous 44B header + 1 second @ 8kHz 8-bit mono (8044B)

section .text
global _start
_start:
    ; Populate 44-byte RIFF/WAVE header directly into [wav_buf + 0..43]
    lea rdi, [rel wav_buf]              ; RDI = RIP-relative base of contiguous WAV buffer
    mov dword [rdi + 0],  0x46464952    ; "RIFF" (Little-Endian ASCII)
    mov dword [rdi + 4],  36 + 8000     ; ChunkSize = 36 + Subchunk2Size
    mov dword [rdi + 8],  0x45564157    ; "WAVE"
    mov dword [rdi + 12], 0x20746D66    ; "fmt "
    mov dword [rdi + 16], 16            ; Subchunk1Size = 16 (PCM)
    mov word  [rdi + 20], 1             ; AudioFormat = 1 (uncompressed PCM)
    mov word  [rdi + 22], 1             ; NumChannels = 1 (Mono)
    mov dword [rdi + 24], 8000          ; SampleRate = 8000 Hz
    mov dword [rdi + 28], 8000          ; ByteRate = 8000 B/s
    mov word  [rdi + 32], 1             ; BlockAlign = 1 byte
    mov word  [rdi + 34], 8             ; BitsPerSample = 8-bit unsigned
    mov dword [rdi + 36], 0x61746164    ; "data"
    mov dword [rdi + 40], 8000          ; Subchunk2Size = 8000 bytes
    add rdi, 44                         ; Advance RDI to start of PCM sample payload (wav_buf + 44)

    ; Zero-division 440Hz-approx square wave (period=18 samples)
    xor r8d, r8d                        ; R8D = phase counter (0..17); 32-bit xor zeros upper R8
    mov ecx, 8000                       ; ECX = sample countdown (8000 samples); zeros upper RCX
.lp:
    mov al, 200                         ; Candidate high amplitude (200)
    mov dl, 56                          ; Candidate low amplitude (56)
    cmp r8d, 9                          ; Compare phase against half-period (9)
    cmovge eax, edx                     ; Branchless select: if (phase >= 9) EAX = EDX (no mispredict!)
    mov [rdi], al                       ; Store 8-bit PCM sample to [wav_buf + 44 + i]
    inc r8d                             ; phase++
    xor edx, edx                        ; EDX = 0 (candidate wrap-around value)
    cmp r8d, 18                         ; Did phase reach period 18?
    cmove r8d, edx                      ; Branchless wrap: if (phase == 18) R8D = 0
    inc rdi                             ; Advance sample write pointer
    dec ecx                             ; Decrement sample count (sets ZF=1 at 0)
    jnz .lp                             ; Macro-op fused loop while ECX != 0

    ; Open/create "sound.wav" and write header + samples in ONE syscall
    mov eax, SYS_OPEN                   ; RAX = 2 (sys_open; zero-extended)
    lea rdi, [rel fname]                ; RDI = "sound.wav"
    mov esi, 577                        ; RSI = O_CREAT | O_WRONLY | O_TRUNC
    mov edx, 420                        ; RDX = 0644 octal (420 decimal)
    syscall                             ; Ring-3 -> Ring-0; returns fd in RAX
    test eax, eax                       ; Check sign of returned fd
    js .err                             ; Branch if SF == 1 (negative -errno)
    mov r12d, eax                       ; Save fd in callee-saved R12D (survives syscalls)
    WRITE_FD r12d, wav_buf, 44 + 8000   ; Single sys_write(fd, wav_buf, 8044)
    mov eax, SYS_CLOSE                  ; RAX = 3 (sys_close)
    mov edi, r12d                       ; RDI = fd
    syscall                             ; Close file
    WRITE_FD STDOUT, msg_ok, len_ok     ; Print completion message
    EXIT_CODE 0                         ; Exit 0
.err:
    EXIT_CODE 1                         ; Exit 1 on open failure
