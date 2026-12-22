; ==============================================================================
; Project: raytrace_opt.asm (AVX2 8-Pixel-at-a-Time Branchless Raytracer)
; Description: Vectorized 3D Sphere Raytracer in pure x86-64 AVX2 assembly
;              Produces bit-for-bit identical render.ppm to raytrace_unopt.asm
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 8-Lane SIMD Pipeline & Fast Background Path)
; ==============================================================================
;
;  Byte-by-Byte YMM Register Layout (8 x 32-bit signed integers = 256 bits):
;   +--------+--------+--------+--------+--------+--------+--------+--------+
;   | Lane 0 | Lane 1 | Lane 2 | Lane 3 | Lane 4 | Lane 5 | Lane 6 | Lane 7 |
;   |  x+0   |  x+1   |  x+2   |  x+3   |  x+4   |  x+5   |  x+6   |  x+7   |
;   +--------+--------+--------+--------+--------+--------+--------+--------+
;    bytes0..3 4..7    8..11   12..15  16..19  20..23  24..27  28..31
;
;  +-------------------------------------------------------------------------+
;  | Hoisted Constants: YMM8=8, YMM9=18, YMM10=577, YMM11=1440000,           |
;  |                    YMM12=60, YMM13=255, YMM14=0                         |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== ROW SETUP (.y_loop: R12D = -160..159) ==============+
;  |  py = -Y * 18 -> VPBROADCASTD YMM15 -> YMM6 = py^2, YMM7 = py*577       |
;  |  YMM0 = [-160, -159, ..., -153], ECX = 40 chunks (40 * 8 = 320 px/row)  |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== 8-PIXEL SIMD CHUNK (.x_loop) =======================+
;  |  VPMULLD  YMM1 = YMM0 * 18 (px)     -> VPMULLD YMM2 = px^2              |
;  |  VPADDD   YMM2 = px^2 + py^2        -> VPCMPGTD YMM3 = (dist_sq > R^2)  |
;  |  VPMULLD  YMM4 = px * 577           -> VPADDD YMM4 += YMM7              |
;  |  VPSRAD   YMM4, 22 -> VPADDD +60    -> VPMAXSD(0) -> VPMINSD(255)       |
;  |  VPMOVMSKB EDX, YMM3 (32-bit mask of all 32 bytes in YMM3)              |
;  |    +--[ EDX == 0xFFFFFFFF ]--> .all_background_8: 3x 8-byte MOVs (24B)  |
;  |    +--[ mixed/hit ]----------> .pack_loop: 8 iterations, SHR EDX, 4     |
;  |  VPADDD YMM0 += YMM8 (advance 8 X coords), DEC ECX / JNZ .x_loop        |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | VZEROUPPER (clears upper 128 bits of YMM0..15; avoids AVX->SSE penalty) |
;  | SYS_OPEN -> SYS_WRITE(file_buf, 307215 B) -> SYS_CLOSE -> EXIT(0)       |
;  +-------------------------------------------------------------------------+
;
; Output PPM P6 Layout (contiguous single-write buffer):
;   [0..14]      : "P6\n320 320\n255\n" (15 bytes)
;   [15..307214] : 320*320*3 RGB bytes (R0, G0, B0, R1, G1, B1, ...)
; ==============================================================================

%include "../../lib/io.inc"

section .data
    filename: db "render.ppm", 0

    WIDTH      equ 320
    HEIGHT     equ 320
    TOTAL_PX   equ WIDTH * HEIGHT
    TOTAL_RGB  equ TOTAL_PX * 3
    LEN_HEADER equ 15
    TOTAL_FILE equ LEN_HEADER + TOTAL_RGB

    msg_done: db "[+] [OPT AVX2] Rendered 320x320 image to render.ppm!", 10
    len_done  equ $ - msg_done

    align 32
    x_step_init: dd -160, -159, -158, -157, -156, -155, -154, -153
    vec_8:       dd 8, 8, 8, 8, 8, 8, 8, 8
    vec_18:      dd 18, 18, 18, 18, 18, 18, 18, 18
    vec_577:     dd 577, 577, 577, 577, 577, 577, 577, 577
    vec_rad_sq:  dd 1440000, 1440000, 1440000, 1440000, 1440000, 1440000, 1440000, 1440000
    vec_60:      dd 60, 60, 60, 60, 60, 60, 60, 60
    vec_255:     dd 255, 255, 255, 255, 255, 255, 255, 255
    vec_zero:    dd 0, 0, 0, 0, 0, 0, 0, 0

section .bss
    alignb 32
    file_buf:  resb TOTAL_FILE
    alignb 32
    lane_tmp:  resd 8

section .text
global _start

_start:
    ; Write 15-byte PPM header directly into file_buf[0..14] so we only do 1 sys_write
    lea rdi, [file_buf]
    mov dword [rdi],      0x330A3650    ; "P6\n3"
    mov dword [rdi + 4],  0x33203032    ; "20 3"
    mov dword [rdi + 8],  0x320A3032    ; "20\n2"
    mov word  [rdi + 12], 0x3535        ; "55"
    mov byte  [rdi + 14], 10            ; "\n"
    add rdi, LEN_HEADER                 ; rdi -> pixel buffer start

    ; Hoist loop-invariant AVX2 constants into YMM registers
    vmovdqa ymm8,  [rel vec_8]          ; YMM8  = [8, 8, ..., 8] (aligned 32-byte load)
    vmovdqa ymm9,  [rel vec_18]         ; YMM9  = [18, 18, ..., 18]
    vmovdqa ymm10, [rel vec_577]        ; YMM10 = [577, 577, ..., 577]
    vmovdqa ymm11, [rel vec_rad_sq]     ; YMM11 = [1440000, ..., 1440000]
    vmovdqa ymm12, [rel vec_60]         ; YMM12 = [60, 60, ..., 60]
    vmovdqa ymm13, [rel vec_255]        ; YMM13 = [255, 255, ..., 255]
    vpxor   ymm14, ymm14, ymm14         ; YMM14 = [0, 0, ..., 0] (dependency-breaking zero)

    mov r12d, -160                      ; R12D = y in [-160..159] (zero-extends R12)

.y_loop:
    cmp r12d, 160                       ; Done all 320 rows?
    jge .done_render

    ; py = -y * 18, broadcast across all 8 lanes in ymm15
    mov eax, r12d
    neg eax                             ; EAX = -y
    imul eax, 18                        ; EAX = py = -y * 18
    vmovd xmm0, eax                     ; Move scalar EAX into low 32 bits of XMM0
    vpbroadcastd ymm15, xmm0            ; Broadcast XMM0[0] to all 8 lanes of YMM15
    vpmulld ymm6, ymm15, ymm15          ; YMM6 = py^2 across 8 lanes (row-invariant)
    vpmulld ymm7, ymm15, ymm10          ; YMM7 = py * 577 across 8 lanes (row-invariant)

    vmovdqa ymm0, [rel x_step_init]     ; YMM0 = [-160, -159, ..., -153]
    mov ecx, 40                         ; ECX = 320 / 8 = 40 vector chunks per row

.x_loop:
    ; px = x * 18
    vpmulld ymm1, ymm0, ymm9            ; YMM1 = 8x px = x * 18
    vpmulld ymm2, ymm1, ymm1            ; YMM2 = 8x px^2
    vpaddd  ymm2, ymm2, ymm6            ; YMM2 = 8x dist_sq = px^2 + py^2

    ; Mask: 0xFFFFFFFF where dist_sq <= RADIUS_SQ (i.e. NOT dist_sq > RADIUS_SQ)
    vpcmpgtd ymm3, ymm2, ymm11          ; YMM3[i] = (dist_sq[i] > 1440000) ? 0xFFFFFFFF : 0

    ; Diffuse intensity = ((px * 577 + py * 577) >> 22) + 60, clamped to [0, 255]
    vpmulld ymm4, ymm1, ymm10           ; YMM4 = 8x (px * 577)
    vpaddd  ymm4, ymm4, ymm7            ; YMM4 = 8x (px*577 + py*577)
    vpsrad  ymm4, ymm4, 22              ; Arithmetic right shift 8 lanes by 22 bits
    vpaddd  ymm4, ymm4, ymm12           ; Add ambient +60 to all 8 lanes
    vpmaxsd ymm4, ymm4, ymm14           ; Signed max with 0 (clamp >= 0)
    vpminsd ymm4, ymm4, ymm13           ; Signed min with 255 (clamp <= 255)

    ; Store 8 intensities + 8 hit/miss masks to stack-aligned scratch for fast RGB pack
    vmovdqa [rel lane_tmp], ymm4        ; Spill 8 x 32-bit intensities to L1-cached .bss
    vmovd eax, xmm3                     ; Extract lane 0 mask
    vpmovmskb edx, ymm3                 ; EDX = 32-bit mask of MSB of each byte in YMM3
    cmp edx, -1                         ; All 32 bits == 1 means all 8 pixels missed sphere
    je .all_background_8                ; Fast path: write 24 bytes in 3 qword stores

    ; Unpack 8 pixels (branchless via cmov or fast scalar pack from ymm4/ymm3)
    lea r8, [rel lane_tmp]              ; R8 = base of 8-int intensity array
    xor ebx, ebx                        ; EBX = lane index (0..7)
.pack_loop:
    test edx, 1                         ; Check bit 0 of current lane's 4-bit mask
    jnz .is_bg                          ; Non-zero -> background pixel
    mov eax, [r8 + rbx*4]               ; EAX = lane_tmp[EBX]
    mov esi, eax
    shr esi, 1                          ; R = intensity / 2
    mov [rdi], sil                      ; Store R
    mov [rdi + 1], al                   ; Store G
    mov [rdi + 2], al                   ; Store B
    jmp .next_px
.is_bg:
    mov byte [rdi], 15                  ; Background R=15
    mov byte [rdi + 1], 22              ; Background G=22
    mov byte [rdi + 2], 36              ; Background B=36
.next_px:
    add rdi, 3                          ; Next RGB pixel
    shr edx, 4                          ; Shift out 4 mask bits for this 32-bit lane
    inc ebx
    cmp ebx, 8
    jl .pack_loop

    vpaddd ymm0, ymm0, ymm8             ; Advance all 8 X coordinates by +8
    dec ecx
    jnz .x_loop

    inc r12d
    jmp .y_loop

.all_background_8:
    ; Fast 8-pixel navy background fill: (15, 22, 36) x 8 = 24 bytes
    mov rax, 0x160F24160F24160F         ; packed bytes: 0F 16 24 0F 16 24 0F 16
    mov [rdi], rax
    mov rax, 0x0F24160F24160F24         ; 24 0F 16 24 0F 16 24 0F
    mov [rdi + 8], rax
    mov rax, 0x24160F24160F2416         ; 16 24 0F 16 24 0F 16 24
    mov [rdi + 16], rax
    add rdi, 24
    vpaddd ymm0, ymm0, ymm8
    dec ecx
    jnz .x_loop

    inc r12d
    jmp .y_loop

.done_render:
    vzeroupper                          ; avoid AVX->SSE transition penalty

    ; Single open -> single write (header + pixels) -> close
    mov eax, SYS_OPEN
    lea rdi, [rel filename]
    mov esi, 577                        ; O_CREAT | O_WRONLY | O_TRUNC
    mov edx, 420                        ; 0644
    syscall
    test eax, eax
    js .error
    mov r12d, eax                       ; save fd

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
