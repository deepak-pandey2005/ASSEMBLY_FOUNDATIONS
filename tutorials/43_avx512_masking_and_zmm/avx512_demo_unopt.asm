; ==============================================================================
; tutorials/43_avx512_masking_and_zmm/avx512_demo_unopt.asm
; Unoptimized baseline: scalar conditional masked 16-int array addition
; ==============================================================================
;
; CPU EXECUTION VISUAL (Scalar Branch-Per-Lane vs AVX-512 {k1}{z}):
; +----------------------------------------------------------------------------+
; | Loop ECX = 0 .. 15 (16 iterations, data-dependent branch every element):   |
; |   bt r8d, ecx (bit test mask16[ecx] -> CF)                                 |
; |     |-- CF=1 (even lane) --> eax = arr_a[rcx] + arr_b[rcx] --> out[rcx]    |
; |     +-- CF=0 (odd lane)  --> out[rcx] = 0                                  |
; |   inc ecx ; cmp ecx, 16 ; jl .loop  (16x loop overhead + alternating br)   |
; +----------------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 64
    arr_a: dd 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16
    arr_b: dd 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
    mask16: dw 0x5555                   ; every even lane (0,2,4,...,14)
    msg_ok: db "[+] [UNOPT] Scalar masked 16-lane add complete.", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 64
    out_arr: resd 16

section .text
global _start
_start:
    lea rsi, [rel arr_a]            ; RSI = base address of arr_a
    lea rdx, [rel arr_b]            ; RDX = base address of arr_b
    lea rdi, [rel out_arr]          ; RDI = base address of out_arr
    movzx r8d, word [rel mask16]    ; Zero-extend 16-bit mask 0x5555 -> R8D (and R8[63:32]=0)
    xor ecx, ecx                    ; ECX = 0 (lane index 0..15, zero-extends RCX)
.loop:
    bt r8d, ecx                     ; Copy bit ECX of R8D into RFLAGS.CF
    jnc .zero                       ; If CF=0 (odd lane), jump to zero-store path
    mov eax, [rsi + rcx*4]          ; Load 32-bit arr_a[rcx] (zero-extends RAX)
    add eax, [rdx + rcx*4]          ; EAX = arr_a[rcx] + arr_b[rcx]
    mov [rdi + rcx*4], eax          ; Store sum to out_arr[rcx]
    jmp .next                       ; Skip zero path
.zero:
    mov dword [rdi + rcx*4], 0      ; Store 0 to masked-off lane out_arr[rcx]
.next:
    inc ecx                         ; Advance lane index (updates ZF/SF/OF)
    cmp ecx, 16                     ; Compare ECX < 16
    jl .loop                        ; Macro-op fused loop branch

    WRITE_FD STDOUT, msg_ok, len_ok ; Print completion message
    EXIT_CODE 0                     ; sys_exit(0)
