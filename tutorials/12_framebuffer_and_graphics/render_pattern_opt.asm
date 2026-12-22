; ==============================================================================
; tutorials/12_framebuffer_and_graphics/render_pattern_opt.asm
; Optimized AVX2 + Single-Syscall 256x256 PPM Gradient Renderer
;
; CPU Execution Visual — AVX2 8-Lane Coordinate Generator + Single-Write I/O:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. Header copy: rep movsb copies 15B PPM header into file_buf[0..14]    │
;   │ 2. AVX2 YMM Lane Stepping (8 x 32-bit X coordinates per chunk):         │
;   │      ymm8 = [ 8 | 8 | 8 | 8 | 8 | 8 | 8 | 8 ] (x_step)                  │
;   │      ymm0 = [ 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 ] (x_init)                  │
;   │        │                                                                │
;   │        ├──> vmovdqa [row_tmp], ymm0 ──> .pack (8 pixels -> 24 RGB bytes)│
;   │        └──> vpaddd ymm0, ymm0, ymm8 ──> [ 8 | 9 | 10 | 11 | 12..15 ]    │
;   │      (32 chunks * 8 pixels = 256 pixels/row; 256 rows = 196,608B)       │
;   │ 3. vzeroupper ──> clears YMM[255:128] before syscalls                   │
;   │ 4. Single sys_write(fd, file_buf, 15 + 196608) ──> 1 kernel transition! │
;   └─────────────────────────────────────────────────────────────────────────┘
; ==============================================================================
%include "../../lib/io.inc"     ; Include syscall constants & I/O macros

section .data                   ; Initialized read-write data section
    fname:    db "canvas.ppm", 0
    hdr:      db "P6", 10, "256 256", 10, "255", 10
    hdr_len   equ $ - hdr
    msg_ok:   db "[+] [OPT AVX2] Rendered 256x256 canvas.ppm in 1 sys_write!", 10
    len_ok:   equ $ - msg_ok

    align 32                    ; 32-byte alignment required for vmovdqa (aligned AVX2 load)
    x_init:   dd 0, 1, 2, 3, 4, 5, 6, 7
    x_step:   dd 8, 8, 8, 8, 8, 8, 8, 8

section .bss                    ; Uninitialized zero-filled RAM
    alignb 32                   ; 32-byte aligned buffer
    file_buf: resb 15 + 256 * 256 * 3   ; Header + 196,608B RGB pixels contiguous
    alignb 32
    row_tmp:  resd 8            ; 32-byte aligned scratchpad for YMM0 -> GPR unpacking

section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    lea rdi, [rel file_buf]     ; RDI = &file_buf[0] (destination)
    lea rsi, [rel hdr]          ; RSI = &hdr[0] (source)
    mov ecx, hdr_len            ; RCX = 15 (upper 32b zeroed)
    rep movsb                   ; Copy 15B PPM header to start of file_buf; RDI now at +15

    vmovdqa ymm8, [rel x_step]  ; YMM8 = [8,8,8,8,8,8,8,8] (aligned 256-bit load)
    xor r12d, r12d              ; R12D = y = 0..255 (zero-extends R12[63:32])
.y_lp:
    cmp r12d, 256               ; Check if y >= 256 (fuses with jge)
    jge .write_file             ; Done rasterizing all 256 rows
    vmovdqa ymm0, [rel x_init]  ; YMM0 = [0,1,2,3,4,5,6,7] (reset X vector for new row)
    mov ecx, 32                 ; ECX = 32 chunks (32 * 8 = 256 pixels per row)
.x_lp:
    ; R = x, G = y, B = (x ^ y) & 0xFF
    vmovdqa [rel row_tmp], ymm0 ; Spill 8 x 32-bit X coords to L1d-cached scratchpad
    lea r8, [rel row_tmp]       ; R8 = &row_tmp[0]
    xor ebx, ebx                ; EBX = lane index 0..7
.pack:
    mov eax, [r8 + rbx*4]       ; EAX = row_tmp[lane] (X coordinate)
    mov [rdi], al               ; Store Red   = X[7:0]
    mov [rdi + 1], r12b         ; Store Green = Y[7:0]
    xor eax, r12d               ; EAX = X ^ Y
    mov [rdi + 2], al           ; Store Blue  = (X ^ Y)[7:0]
    add rdi, 3                  ; Advance RGB pixel pointer by 3 bytes
    inc ebx                     ; Next lane (0..7)
    cmp ebx, 8                  ; Check if all 8 lanes packed (fuses with jl)
    jl .pack
    vpaddd ymm0, ymm0, ymm8     ; 8x parallel 32-bit add: X[0..7] += 8
    dec ecx                     ; Decrement chunk counter; sets ZF=1 at 0 (fuses with jnz)
    jnz .x_lp                   ; Next 8-pixel chunk
    inc r12d                    ; y++
    jmp .y_lp                   ; Next row

.write_file:
    vzeroupper                  ; Zero YMM[255:128] to avoid AVX-SSE transition penalties
    mov eax, SYS_OPEN           ; EAX = SYS_open (2)
    lea rdi, [rel fname]        ; RDI = &"canvas.ppm"
    mov esi, 577                ; RSI = O_CREAT | O_WRONLY | O_TRUNC
    mov edx, 420                ; RDX = 0644o (420 decimal)
    syscall                     ; Ring-3 -> Ring-0: open file -> RAX = fd
    test eax, eax               ; Check sign bit (SF=1 if -errno)
    js .err                     ; Jump if negative (open failed)
    mov r12d, eax               ; Save fd in callee-saved R12D
    WRITE_FD r12d, file_buf, 15 + 256 * 256 * 3  ; Single sys_write for header + pixels!
    mov eax, SYS_CLOSE          ; EAX = SYS_close (3)
    mov edi, r12d               ; RDI = fd
    syscall                     ; Ring-3 -> Ring-0: close file
    WRITE_FD STDOUT, msg_ok, len_ok  ; Print completion banner
    EXIT_CODE 0                 ; sys_exit(0)
.err:
    EXIT_CODE 1                 ; sys_exit(1)
