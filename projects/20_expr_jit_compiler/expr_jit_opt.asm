; ==============================================================================
; projects/20_expr_jit_compiler/expr_jit_opt.asm
; Expression-to-x86-64 Native JIT Compiler (compiles RPN / infix tokens to RWX)
; Compiles: 10 4 8 * +  (i.e. 10 + 4 * 8 = 42) into native x86-64 machine code!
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
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 4096
    mov edx, 7
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov r14, rax                        ; jit base
    mov rdi, rax                        ; emit cursor
    lea rsi, [rel tokens]

.emit_lp:
    mov eax, [rsi]
    test eax, eax
    jz .emit_ret
    cmp eax, 'N'
    je .emit_push_imm
    cmp eax, '+'
    je .emit_add
    cmp eax, '*'
    je .emit_mul
    jmp .fail

.emit_push_imm:
    ; Emit: mov eax, imm32 (B8 imm32); push rax (50)
    mov byte  [rdi], 0xB8
    mov edx,  [rsi + 4]
    mov dword [rdi + 1], edx
    mov byte  [rdi + 5], 0x50
    add rdi, 6
    jmp .next_tok

.emit_add:
    ; Emit: pop rcx (59); pop rax (58); add eax, ecx (01 C8); push rax (50)
    mov dword [rdi], 0x50C80158         ; wait: 59 58 01 C8 -> 0xC8015859!
    mov dword [rdi], 0xC8015859
    mov byte  [rdi + 4], 0x50
    add rdi, 5
    jmp .next_tok

.emit_mul:
    ; Emit: pop rcx (59); pop rax (58); imul eax, ecx (0F AF C1); push rax (50)
    mov word  [rdi], 0x5859
    mov dword [rdi + 2], 0x50C1AF0F     ; 0F AF C1 50
    add rdi, 6

.next_tok:
    add rsi, 8
    jmp .emit_lp

.emit_ret:
    ; Emit: pop rax (58); ret (C3)
    mov word [rdi], 0xC358
    call r14
    cmp eax, 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
