; ==============================================================================
; Program: strlen_reverse.asm
; Description: Calculates length of a string and reverses it in-place using pointers
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Two-Pointer In-Place Byte Swap & Callee-Saved Stack:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ reverse_string(RDI = &msg):                                             │
;   │   Stack: push rbx; push r12; push r13 (preserves callee-saved regs)     │
;   │   R12 = &msg[0] (left ptr)                                              │
;   │   call strlen ──> RAX = 15 ──> R13 = 15                                 │
;   │   lea rbx, [r12 + r13 - 1] ──> RBX = &msg[14] (right ptr via AGU)       │
;   │                                                                         │
;   │   .rev_loop (while R12 < RBX):                                          │
;   │     msg: [ 'A' | 's' | ... | 's' | '!' ]                                │
;   │            ^R12                    ^RBX                                 │
;   │     mov al,[r12]; mov dl,[rbx]; mov [r12],dl; mov [rbx],al (8b swap)    │
;   │     inc r12; dec rbx (converge toward center until R12 >= RBX)          │
;   │                                                                         │
;   │ Epilog: pop r13; pop r12; pop rbx; ret ──> writes "!skcoR ylbmessA\n"   │
;   └─────────────────────────────────────────────────────────────────────────┘
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <stdint.h>
;
; static char msg[] = "Assembly Rocks!"; // null-terminated string
;
; size_t my_strlen(const char *str) {
;     size_t len = 0;
;     while (str[len] != '\0') {
;         len++;
;     }
;     return len;
; }
;
; void my_reverse_string(char *str) {
;     size_t len = my_strlen(str);
;     if (len <= 1) return;
;
;     char *left = str;
;     char *right = str + len - 1;
;     while (left < right) {
;         char tmp = *left;
;         *left = *right;
;         *right = tmp;
;         left++;
;         right--;
;     }
; }
;
; int main(void) {
;     my_reverse_string(msg);
;     size_t len = my_strlen(msg);
;     write(STDOUT_FILENO, msg, len);
;     write(STDOUT_FILENO, "\n", 1);
;     _exit(0);
; }
; ==============================================================================

section .data
    msg: db "Assembly Rocks!", 0
    newline: db 10

section .text
global _start

; ------------------------------------------------------------------------------
; strlen: Calculate length of null-terminated string at RDI
; Signature (C): size_t my_strlen(const char *str)
; Returns length in RAX
; ------------------------------------------------------------------------------
strlen:
    xor rax, rax                ; RAX = 0 (length counter; dependency-breaking zero idiom)
.loop:
    cmp byte [rdi + rax], 0     ; L1d byte read: compare *(RDI + RAX) with '\0' (fuses with je)
    je .done                    ; Exit loop if ZF == 1 (null terminator reached)
    inc rax                     ; RAX++ (advance offset)
    jmp .loop                   ; Back-edge jump
.done:
    ret                         ; Return strlen in RAX; pop return RIP

; ------------------------------------------------------------------------------
; reverse_string: Reverses null-terminated string in RDI in-place
; Signature (C): void my_reverse_string(char *str)
; ------------------------------------------------------------------------------
reverse_string:
    push rbx                    ; Save callee-saved RBX on stack (SysV ABI requirement)
    push r12                    ; Save callee-saved R12 on stack
    push r13                    ; Save callee-saved R13 on stack

    mov r12, rdi                ; R12 = left pointer (&str[0]); survives call strlen
    call strlen                 ; RAX = strlen(RDI)
    mov r13, rax                ; R13 = len

    test r13, r13               ; Check if len <= 0 (sets SF/ZF, clears CF/OF)
    jle .done_rev               ; Empty string: skip reversal loop

    lea rbx, [r12 + r13 - 1]    ; RBX = right pointer (&str[len - 1]) via AGU

.rev_loop:
    cmp r12, rbx                ; Compare left vs right pointers (fuses with jge)
    jge .done_rev               ; Done when pointers meet or cross (R12 >= RBX)

    ; Swap bytes: char tmp = *left; *left = *right; *right = tmp;
    mov al, [r12]               ; Load 8-bit *left -> AL (low byte of RAX)
    mov dl, [rbx]               ; Load 8-bit *right -> DL (low byte of RDX)
    mov [r12], dl               ; Store *right -> *left
    mov [rbx], al               ; Store *left -> *right

    inc r12                     ; left++ (advance forward)
    dec rbx                     ; right-- (step backward)
    jmp .rev_loop               ; Continue inward

.done_rev:
    pop r13                     ; Restore callee-saved R13 (LIFO order)
    pop r12                     ; Restore callee-saved R12
    pop rbx                     ; Restore callee-saved RBX
    ret                         ; Pop return RIP and return to _start

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; 1. Reverse string in-place
    ; C equivalent: my_reverse_string(msg);
    lea rdi, [msg]              ; RDI = &msg[0] (1st SysV arg)
    call reverse_string         ; Reverses "Assembly Rocks!" in .data in-place

    ; 2. Print reversed string to stdout
    ; C equivalent: write(1, msg, strlen(msg));
    lea rdi, [msg]              ; RDI = &msg[0]
    call strlen                 ; RAX = 15
    mov rdx, rax                ; RDX = 15 (3rd syscall arg: byte count)
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    lea rsi, [msg]              ; RSI = &msg[0] (2nd syscall arg: buffer)
    syscall                     ; Ring-3 -> Ring-0: writes "!skcoR ylbmessA"

    ; Print newline
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    lea rsi, [newline]          ; RSI = &newline (10)
    mov rdx, 1                  ; RDX = 1 byte
    syscall                     ; Ring-3 -> Ring-0: writes '\n'

    ; Clean exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
