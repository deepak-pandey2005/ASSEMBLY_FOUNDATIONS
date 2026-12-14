; ==============================================================================
; tutorials/12_framebuffer_and_graphics/render_pattern_opt.asm
; Optimized AVX2 + Single-Syscall 256x256 PPM Gradient Renderer
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    fname:    db "canvas.ppm", 0
    hdr:      db "P6", 10, "256 256", 10, "255", 10
    hdr_len   equ $ - hdr
    msg_ok:   db "[+] [OPT AVX2] Rendered 256x256 canvas.ppm in 1 sys_write!", 10
    len_ok:   equ $ - msg_ok

    align 32
    x_init:   dd 0, 1, 2, 3, 4, 5, 6, 7
    x_step:   dd 8, 8, 8, 8, 8, 8, 8, 8

section .bss
    alignb 32
    file_buf: resb 15 + 256 * 256 * 3
    alignb 32
    row_tmp:  resd 8

section .text
global _start
_start:
    lea rdi, [rel file_buf]
    lea rsi, [rel hdr]
    mov ecx, hdr_len
    rep movsb

    vmovdqa ymm8, [rel x_step]
    xor r12d, r12d                      ; y = 0..255
.y_lp:
    cmp r12d, 256
    jge .write_file
    vmovdqa ymm0, [rel x_init]          ; x = [0..7]
    mov ecx, 32                         ; 256 / 8 = 32 chunks
.x_lp:
    ; R = x, G = y, B = (x ^ y) & 0xFF
    vmovdqa [rel row_tmp], ymm0
    lea r8, [rel row_tmp]
    xor ebx, ebx
.pack:
    mov eax, [r8 + rbx*4]
    mov [rdi], al
    mov [rdi + 1], r12b
    xor eax, r12d
    mov [rdi + 2], al
    add rdi, 3
    inc ebx
    cmp ebx, 8
    jl .pack
    vpaddd ymm0, ymm0, ymm8
    dec ecx
    jnz .x_lp
    inc r12d
    jmp .y_lp

.write_file:
    vzeroupper
    mov eax, SYS_OPEN
    lea rdi, [rel fname]
    mov esi, 577
    mov edx, 420
    syscall
    test eax, eax
    js .err
    mov r12d, eax
    WRITE_FD r12d, file_buf, 15 + 256 * 256 * 3
    mov eax, SYS_CLOSE
    mov edi, r12d
    syscall
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.err:
    EXIT_CODE 1
