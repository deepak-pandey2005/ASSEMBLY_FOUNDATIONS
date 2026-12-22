; Kata (04_control_flow): Sum 1..9 (= 45) - 3 = 42 in a loop
;
; CPU Execution Visual — Countdown Loop & Branch Predictor:
;
;   xor eax, eax  -->  EAX = 0   (accumulator; upper 32b of RAX zeroed)
;   mov ecx, 9    -->  ECX = 9   (loop counter; upper 32b of RCX zeroed)
;          |
;          v
;   +--> .l: [TODO: add eax, ecx; dec ecx; jnz .l]
;   |        (iter 1..9: EAX += 9+8+...+1 = 45; ECX=0 sets ZF=1 -> loop exits)
;   +--------+
;          |
;          v
;   sub eax, 3    -->  EAX = 45 - 3 = 42
;   mov edi, eax  -->  RDI = 42  (1st syscall arg)
;   mov eax, 60   -->  RAX = 60  (SYS_exit)
;   syscall       -->  Ring-3 -> Ring-0: _exit(42)
;
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    xor eax, eax                ; EAX = 0 (zeroing idiom; clears RAX[63:32] and breaks dep)
    mov ecx, 9                  ; ECX = 9 (loop counter; 32-bit write zeroes RCX[63:32])
.l:
    ; TODO: add ecx to eax and loop
    sub eax, 3                  ; EAX -= 3 (45 - 3 = 42); updates ZF/SF/CF/OF
    mov edi, eax                ; EDI = EAX (exit code 42; zeroes RDI[63:32])
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: exit(RDI)
