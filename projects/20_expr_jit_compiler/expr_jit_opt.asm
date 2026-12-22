; ==============================================================================
; projects/20_expr_jit_compiler/expr_jit_opt.asm
; Expression-to-x86-64 Native JIT Compiler (compiles RPN / infix tokens to RWX)
; Compiles: 10 4 8 * +  (i.e. 10 + 4 * 8 = 42) into native x86-64 machine code!
;
; CPU Execution & JIT Codegen + Hardware Stack Evaluation Flow:
;   +-----------------------------------------------------------------------+
;   | 1. Ring-3 -> Ring-0 syscall SYS_MMAP(4096B, PROT_RWX=7, MAP_ANON)     |
;   |    -> R14 = jit_base, RDI = write_cursor, RSI = &tokens[0]            |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 2. Token-to-x86-64 Machine Code Emitter Loop (.emit_lp):              |
;   |    ('N', 10) -> B8 0A000000 50     (mov eax, 10; push rax)            |
;   |    ('N',  4) -> B8 04000000 50     (mov eax, 4;  push rax)            |
;   |    ('N',  8) -> B8 08000000 50     (mov eax, 8;  push rax)            |
;   |    ('*',  0) -> 59 58 0FAF C1 50   (pop rcx; pop rax; imul eax,ecx;   |
;   |                                     push rax)                         |
;   |    ('+',  0) -> 59 58 01 C8 50     (pop rcx; pop rax; add eax,ecx;    |
;   |                                     push rax)                         |
;   |    ( 0 ,  0) -> 58 C3              (pop rax; ret)                     |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 3. call r14 -> CPU fetches & executes emitted bytes from L1i/RWX page |
;   |    Hardware RSP stack trace: [10] -> [10,4] -> [10,4,8] -> [10,32]    |
;   |    -> [42] -> pop rax (RAX=42) -> ret -> cmp eax, 42 -> SYS_WRITE     |
;   +-----------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

section .data
    ; Token stream: ('N', 10), ('N', 4), ('N', 8), ('*', 0), ('+', 0), (0, 0)
    align 8
    tokens:
        dd 'N', 10
        dd 'N', 4
        dd 'N', 8
        dd '*', 0
        dd '+', 0
        dd 0, 0
    msg_ok: db "[+] [OPT EXPR-JIT] Compiled '10 + 4 * 8' to native x86-64 -> 42!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    ; Allocate 4KB RWX JIT page
    mov eax, SYS_MMAP                   ; RAX = 9 (sys_mmap); 32-bit write zero-extends RAX[63:32]=0
    xor edi, edi                        ; RDI = NULL (kernel chooses virtual address)
    mov esi, 4096                       ; RSI = 4096 bytes (1 x86-64 4 KiB page)
    mov edx, 7                          ; RDX = PROT_READ(1) | PROT_WRITE(2) | PROT_EXEC(4)
    mov r10d, 0x22                      ; R10 = MAP_PRIVATE(0x02) | MAP_ANONYMOUS(0x20)
    mov r8, -1                          ; R8 = -1 (no file descriptor)
    xor r9d, r9d                        ; R9 = 0 (offset)
    syscall                             ; Ring-3 -> Ring-0; RAX = RWX page VA (or -errno)
    cmp rax, -4095                      ; Check kernel error range [-4095, -1]
    jae .fail                           ; Unsigned >= (CF=0) jumps on error
    mov r14, rax                        ; jit base (saved in callee-saved R14 for call r14)
    mov rdi, rax                        ; emit cursor (points into RWX JIT buffer)
    lea rsi, [rel tokens]               ; RSI = RIP-relative pointer to 8-byte token pairs

.emit_lp:
    mov eax, [rsi]                      ; Load 4-byte token tag ('N', '+', '*', or 0); zero-extends RAX
    test eax, eax                       ; ZF=1 if tag == 0 (end-of-stream sentinel)
    jz .emit_ret                        ; Emit epilogue (pop rax; ret)
    cmp eax, 'N'                        ; Compare tag against numeric literal 'N'
    je .emit_push_imm
    cmp eax, '+'                        ; Compare tag against addition operator '+'
    je .emit_add
    cmp eax, '*'                        ; Compare tag against multiplication operator '*'
    je .emit_mul
    jmp .fail                           ; Unknown token -> abort

.emit_push_imm:
    ; Emit: mov eax, imm32 (B8 imm32); push rax (50)
    mov byte  [rdi], 0xB8               ; Opcode 0xB8 = MOV EAX, imm32 (zero-extends RAX)
    mov edx,  [rsi + 4]                 ; Load 32-bit integer operand from token[1]
    mov dword [rdi + 1], edx            ; Store little-endian imm32 right after 0xB8
    mov byte  [rdi + 5], 0x50           ; Opcode 0x50 = PUSH RAX (decrements RSP by 8)
    add rdi, 6                          ; Advance emit cursor by 6 bytes
    jmp .next_tok

.emit_add:
    ; Emit: pop rcx (59); pop rax (58); add eax, ecx (01 C8); push rax (50)
    mov dword [rdi], 0x50C80158         ; wait: 59 58 01 C8 -> 0xC8015859! (dead store overwritten below)
    mov dword [rdi], 0xC8015859         ; Little-endian bytes: 59 (pop rcx), 58 (pop rax), 01 C8 (add eax, ecx)
    mov byte  [rdi + 4], 0x50           ; Byte 4: 50 (push rax)
    add rdi, 5                          ; Advance emit cursor by 5 bytes
    jmp .next_tok

.emit_mul:
    ; Emit: pop rcx (59); pop rax (58); imul eax, ecx (0F AF C1); push rax (50)
    mov word  [rdi], 0x5859             ; Little-endian 2-byte store: 59 (pop rcx), 58 (pop rax)
    mov dword [rdi + 2], 0x50C1AF0F     ; Little-endian 4-byte store: 0F AF C1 (imul eax, ecx), 50 (push rax)
    add rdi, 6                          ; Advance emit cursor by 6 bytes

.next_tok:
    add rsi, 8                          ; Advance token pointer by 8 bytes (2 x dword)
    jmp .emit_lp

.emit_ret:
    ; Emit: pop rax (58); ret (C3)
    mov word [rdi], 0xC358              ; Little-endian 2-byte store: 58 (pop rax), C3 (ret)
    call r14                            ; Push return RIP on stack & jump into JIT RWX page!
    cmp eax, 42                         ; Verify JIT result in EAX == 10 + 4 * 8 = 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
