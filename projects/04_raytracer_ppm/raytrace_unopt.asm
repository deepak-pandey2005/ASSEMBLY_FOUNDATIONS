; ==============================================================================
; Project: raytrace_unopt.asm
; Description: 3D Sphere Raytracer with directional diffuse lighting in pure assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU EXECUTION VISUALIZATION (Scalar Ray-Sphere Loop & PPM File Output)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | Nested Pixel Loop: R12 (Y: -160..+159) x R13 (X: -160..+159)            |
;  | RDI -> image_buf (307,200 bytes = 320 x 320 x 3 RGB)                    |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== PER-PIXEL SHADER (.x_loop) =========================+
;  |  1. Ray Dir:  R8 = X * 6 (dx), R9 = -Y * 6 (dy), R10 = 1000 (dz)        |
;  |  2. Sphere Hit Test (at t = 3):                                         |
;  |       P_x = R8 * 3, P_y = R9 * 3                                        |
;  |       R14 = P_x^2 + P_y^2  vs  RADIUS_SQ (1,440,000)                    |
;  |       +--[ R14 > 1,440,000 ]--> .background: [RDI] = (15, 22, 36)       |
;  |       +--[ R14 <= 1,440,000 ]-> Diffuse Dot Product:                    |
;  |            R15 = ((P_x * 577 + P_y * 577) >> 22) + 60                   |
;  |            Clamp R15 to [0..255]                                        |
;  |            [RDI] = (R15>>1, R15, R15)  [Cyan-tinted sphere]             |
;  |  3. RDI += 3, R13++                                                     |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | Ring-3 -> Ring-0 Output:                                                |
;  |   SYS_OPEN("render.ppm", 577, 420) -> SYS_WRITE(header, 15)             |
;  |   -> SYS_WRITE(image_buf, 307200) -> SYS_CLOSE -> SYS_EXIT(0)           |
;  +-------------------------------------------------------------------------+
;

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <fcntl.h>
; #include <unistd.h>
; #include <stdint.h>
; #include <math.h>
;
; #define WIDTH     320
; #define HEIGHT    320
; #define SPHERE_Z  3000
; #define RADIUS_SQ 1440000 // R = 1200
;
; // Fixed-point directional light vector
; static const int L_x = 577, L_y = 577, L_z = -577;
;
; int main(void) {
;     uint8_t img[HEIGHT][WIDTH][3];
;
;     for (int y = -160; y < 160; y++) {
;         for (int x = -160; x < 160; x++) {
;             // Ray direction D = (x * 6, y * 6, 1000)
;             int dx = x * 6, dy = y * 6, dz = 1000;
;             // Solve ray-sphere intersection: dot(D, D)*t^2 - 2*dz*SPHERE_Z*t + (SPHERE_Z^2 - R^2) = 0
;             // If discriminant >= 0 (ray hits sphere):
;             //   Compute surface normal N = (HitPoint - Center) / Radius
;             //   Compute diffuse lighting intensity: dot(N, L)
;             //   img[y+160][x+160] = RGB(shading, shading/2, shading/4);
;             // Else (background sky):
;             //   img[y+160][x+160] = RGB(20, 25, 45);
;         }
;     }
;
;     int fd = open("render.ppm", O_CREAT | O_WRONLY | O_TRUNC, 0644);
;     write(fd, "P6\n320 320\n255\n", 15);
;     write(fd, img, sizeof(img));
;     close(fd);
;     _exit(0);
; }
; ==============================================================================

section .data
    filename: db "render.ppm", 0

    WIDTH     equ 320
    HEIGHT    equ 320
    TOTAL_PX  equ WIDTH * HEIGHT
    TOTAL_RGB equ TOTAL_PX * 3

    ppm_header:
        db "P6", 10
        db "320 320", 10
        db "255", 10
    len_header equ $ - ppm_header

    msg_done: db "[+] 3D Sphere Raytracer rendered 320x320 image to render.ppm!", 10
    len_done: equ $ - msg_done

    ; Sphere parameters (fixed point scale 1000)
    ; Center: (0, 0, 3000), Radius = 1200 -> Radius^2 = 1,440,000
    SPHERE_Z equ 3000
    RADIUS_SQ equ 1440000

    ; Directional Light Vector (normalized approx: L_x = 577, L_y = 577, L_z = -577)
    LIGHT_X equ 577
    LIGHT_Y equ 577
    LIGHT_Z equ -577

section .bss
    fd:        resq 1
    image_buf: resb TOTAL_RGB

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. RAYTRACING LOOP OVER ALL PIXELS (X in -160..159, Y in -160..159)
    ; Ray origin O = (0, 0, 0)
    ; Ray direction D = (X * 6, Y * 6, 1000)
    ; --------------------------------------------------------------------------
    lea rdi, [image_buf]
    mov r12, -160                       ; Y loop (-160 to +159)

.y_loop:
    cmp r12, 160
    jge .done_render

    mov r13, -160                       ; X loop (-160 to +159)

.x_loop:
    cmp r13, 160                        ; End of row (X == 160)?
    jge .next_y

    ; Ray direction D:
    ; dx = r13 * 6, dy = -r12 * 6 (flip Y for standard screen coordinates)
    mov rax, r13                        ; RAX = X (-160..159)
    imul rax, 6                         ; Signed 64-bit multiply: RAX = X * 6
    mov r8, rax                         ; R8 = dx

    mov rax, r12                        ; RAX = Y
    neg rax                             ; Two's complement negate: RAX = -Y
    imul rax, 6                         ; RAX = -Y * 6
    mov r9, rax                         ; R9 = dy

    mov r10, 1000                       ; R10 = dz

    ; Check if ray intersects sphere:
    ; Ray: P(t) = (dx*t, dy*t, dz*t) / 1000
    ; At t ≈ SPHERE_Z / dz = 3000 / 1000 = 3:
    ; P_x = dx * 3, P_y = dy * 3
    ; Distance squared from sphere center (0, 0): dist_sq = P_x^2 + P_y^2
    mov rax, r8
    imul rax, 3                         ; P_x = dx * 3
    imul rax, rax                       ; P_x^2
    mov r14, rax                        ; R14 = P_x^2

    mov rax, r9
    imul rax, 3                         ; P_y = dy * 3
    imul rax, rax                       ; P_y^2
    add r14, rax                        ; R14 = dist_sq = P_x^2 + P_y^2 (updates RFLAGS)

    ; If dist_sq > RADIUS_SQ, ray misses sphere -> Background color (Dark Slate)
    cmp r14, RADIUS_SQ                  ; Compare against 1,440,000
    jg .background                      ; Signed > -> miss

    ; HIT! Compute diffuse shading
    ; Normal vector at hit point approx:
    ; N_x = P_x = r8 * 3
    ; N_y = P_y = r9 * 3
    ; N_z = -sqrt(RADIUS_SQ - dist_sq)
    ; Dot product with light (LIGHT_X, LIGHT_Y, LIGHT_Z):
    ; diffuse = (N_x * LIGHT_X + N_y * LIGHT_Y + N_z * LIGHT_Z)
    mov rax, r8
    imul rax, 3                         ; N_x
    imul rax, LIGHT_X                   ; N_x * 577
    mov r15, rax

    mov rax, r9
    imul rax, 3                         ; N_y
    imul rax, LIGHT_Y                   ; N_y * 577
    add r15, rax                        ; R15 = N_x*577 + N_y*577

    ; Normalize intensity to 0..255
    sar r15, 22                         ; Arithmetic shift right by 22 bits (signed divide by 2^22)
    add r15, 60                         ; Add ambient light base (+60)
    cmp r15, 0                          ; Clamp lower bound to 0
    jge .check_max
    xor r15, r15
.check_max:
    cmp r15, 255                        ; Clamp upper bound to 255
    jle .store_color
    mov r15, 255

.store_color:
    ; Cyan-tinted shaded sphere: Red = intensity/2, Green = intensity, Blue = intensity
    mov rax, r15
    shr rax, 1                          ; Logical shift right by 1 (unsigned intensity / 2)
    mov [rdi], al                       ; Red byte
    mov [rdi + 1], r15b                 ; Green byte (low 8 bits of R15)
    mov [rdi + 2], r15b                 ; Blue byte
    add rdi, 3                          ; Advance RGB pixel pointer by 3 bytes
    jmp .next_x

.background:
    ; Background pixel: Navy Blue (R=15, G=22, B=36)
    mov byte [rdi], 15
    mov byte [rdi + 1], 22
    mov byte [rdi + 2], 36
    add rdi, 3

.next_x:
    inc r13                             ; X++
    jmp .x_loop

.next_y:
    inc r12                             ; Y++
    jmp .y_loop

.done_render:
    ; --------------------------------------------------------------------------
    ; 2. WRITE RENDERED IMAGE: sys_open("render.ppm", O_CREAT|O_WRONLY|O_TRUNC, 0644)
    ; --------------------------------------------------------------------------
    mov rax, 2                          ; sys_open
    lea rdi, [filename]
    mov rsi, 577                        ; O_CREAT | O_WRONLY | O_TRUNC
    mov rdx, 420                        ; 0644
    syscall

    cmp rax, 0
    jl .error
    mov [fd], rax

    ; Write Header
    mov rax, 1                          ; sys_write
    mov rdi, [fd]
    lea rsi, [ppm_header]
    mov rdx, len_header
    syscall

    ; Write Pixel Buffer
    mov rax, 1                          ; sys_write
    mov rdi, [fd]
    lea rsi, [image_buf]
    mov rdx, TOTAL_RGB
    syscall

    ; Close File
    mov rax, 3                          ; sys_close
    mov rdi, [fd]
    syscall

    ; Print Done
    mov rax, 1                          ; sys_write
    mov rdi, 1                          ; stdout
    lea rsi, [msg_done]
    mov rdx, len_done
    syscall

    ; Exit
    mov rax, 60
    xor rdi, rdi
    syscall

.error:
    mov rax, 60
    mov rdi, 1
    syscall
