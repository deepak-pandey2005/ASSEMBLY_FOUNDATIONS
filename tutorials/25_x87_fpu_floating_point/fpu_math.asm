; ==============================================================================
; Program: fpu_math.asm
; Description: x87 FPU transcendental math: Pi, square root of 2, and sine calculation
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <math.h>
; #include <stdio.h>
; #include <unistd.h>
;
; int main(void) {
;     // 1. Compute sqrt(2.0) * 1000
;     double val = 2.0;
;     double root = sqrt(val); // ~1.41421356...
;     uint32_t int_part = (uint32_t)(root * 1000.0); // 1414
;
;     printf("[+] x87 FPU sqrt(2) * 1000 (Expected: 1414): %u\n", int_part);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (x87 80-Bit FPU Register Stack & Decimal Conversion):
; ------------------------------------------------------------------------------
;   x87 FPU uses a circular 8-level 80-bit extended-precision stack (ST(0)..ST(7)).
;   TOP field in FPU Status Word tracks the current stack top ST(0).
;
;   [ finit ]                  --> Clears FPU Tag Word (all empty), Control=0x037F
;       |
;       v
;   [ fld dword [two] ]        --> TOP -= 1; converts IEEE-754 32b 2.0f -> 80b
;       |                          ST(0) = 2.000000000000000000...
;       v
;   [ fsqrt ]                  --> ST(0) = sqrt(ST(0)) = 1.414213562373095048...
;       |
;       v
;   [ fmul dword [scale_1000] ] -> ST(0) = ST(0) * 1000.0 = 1414.21356...
;       |
;       v
;   [ fistp dword [int_result] ]-> Rounds ST(0) to nearest int (1414), stores
;                                  32-bit signed int, and POPS stack (TOP += 1).
;
;   Integer-to-ASCII (print_uint32):
;   EAX = 1414 -> div 10 -> '4','1','4','1' written right-to-left -> sys_write
; ==============================================================================

section .data
    two:        dd 2.0              ; IEEE-754 single-precision float (0x40000000)
    scale_1000: dd 1000.0           ; Scale factor to print 3 decimal places

    msg_sqrt:   db "[+] x87 FPU sqrt(2) * 1000 (Expected: 1414): "
    len_sqrt:   equ $ - msg_sqrt

    newline:    db 10

section .bss
    int_result: resd 1              ; 32-bit integer destination for fistp
    num_str:    resb 16             ; 16-byte ASCII decimal buffer

section .text
global _start

; ------------------------------------------------------------------------------
; Routine: print_uint32
; Input: EAX = 32-bit unsigned integer to print in ASCII decimal
; Clobbers: EAX, EBX, EDX, RDI, RSI, RCX, R11 (via syscall)
; ------------------------------------------------------------------------------
print_uint32:
    lea rdi, [num_str + 15]         ; Point RDI to end of buffer (build digits right-to-left)
    mov byte [rdi], 0               ; Null-terminate buffer end
    mov ebx, 10                     ; Base-10 divisor (zeros upper 32 bits of RBX)
.dec_loop:
    xor edx, edx                    ; Clear EDX before 64-bit/32-bit div (dividend = EDX:EAX)
    div ebx                         ; EAX = EAX / 10 (quotient), EDX = EAX % 10 (digit 0..9)
    add dl, '0'                     ; Convert digit 0..9 to ASCII '0'..'9' (+0x30)
    dec rdi                         ; Step cursor 1 byte left
    mov [rdi], dl                   ; Store ASCII digit
    test eax, eax                   ; Is quotient == 0? (sets ZF=1 when all digits extracted)
    jnz .dec_loop                   ; Macro-op fused with test: repeat while quotient != 0

    ; Calculate ASCII string length = (&num_str[15]) - RDI
    lea rdx, [num_str + 15]         ; RDX = end pointer
    sub rdx, rdi                    ; RDX = exact byte count

    mov rax, 1                      ; RAX = 1 (sys_write)
    mov rsi, rdi                    ; RSI = pointer to first ASCII digit
    mov rdi, 1                      ; RDI = 1 (STDOUT_FILENO)
    syscall                         ; Ring-3 -> Ring-0 kernel transition
    ret                             ; Return to caller

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; --------------------------------------------------------------------------
    ; 1. COMPUTE SQRT(2.0) USING x87 FPU
    ; C equivalent: double root = sqrt(2.0) * 1000.0;
    ; --------------------------------------------------------------------------
    finit                           ; Initialize x87 FPU (wait + fninit: reset CW/SW/TW, TOP=0)
    fld   dword [two]               ; Load 32-bit float [two], convert to 80-bit, push onto ST(0)
    fsqrt                           ; Replace ST(0) with hardware square root of ST(0)

    ; Multiply by 1000.0 to inspect fixed-point integer
    fmul  dword [scale_1000]        ; ST(0) *= 1000.0f (80-bit internal precision)

    ; Convert floating point in ST(0) to 32-bit signed integer and pop FPU stack
    ; C equivalent: uint32_t int_result = (uint32_t)ST(0);
    fistp dword [int_result]        ; Store rounded integer (1414) to memory & pop ST(0)

    ; --------------------------------------------------------------------------
    ; 2. PRINT FORMATTED RESULT
    ; --------------------------------------------------------------------------
    mov rax, 1                      ; RAX = 1 (sys_write)
    mov rdi, 1                      ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_sqrt]             ; RSI = prefix string pointer
    mov rdx, len_sqrt               ; RDX = byte length
    syscall                         ; Ring-3 -> Ring-0 kernel transition

    mov eax, [int_result]           ; Load 32-bit result (1414) into EAX (zeros upper RAX)
    call print_uint32               ; Print "1414" to stdout

    mov rax, 1                      ; RAX = 1 (sys_write)
    mov rdi, 1                      ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [newline]              ; RSI = "\n"
    mov rdx, 1                      ; RDX = 1 byte
    syscall                         ; Ring-3 -> Ring-0 kernel transition

    ; Clean exit
    mov rax, 60                     ; RAX = 60 (sys_exit)
    xor rdi, rdi                    ; RDI = 0
    syscall                         ; Terminate process
