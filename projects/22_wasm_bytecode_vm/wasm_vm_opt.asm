; ==============================================================================
; projects/22_wasm_bytecode_vm/wasm_vm_opt.asm
; WebAssembly (\0asm v1) Stack-Machine Bytecode Interpreter in Pure Assembly
; Validates magic/version + executes: i32.const 6; i32.const 7; i32.mul; end -> 42
; ==============================================================================
; Byte-by-Byte WASM Binary Header (8 bytes) & Opcodes:
;   [0..3] 00 61 73 6D ("\0asm") | [4..7] 01 00 00 00 (version 1)
;   Opcodes: 0x41 = i32.const <sleb128> | 0x6A = i32.add | 0x6C = i32.mul | 0x0B = end
; ==============================================================================
%include "../../lib/io.inc"

section .data
    wasm_mod:
        db 0x00, 'a', 's', 'm', 1, 0, 0, 0  ; WASM magic + version 1
        db 0x41, 6                          ; i32.const 6
        db 0x41, 7                          ; i32.const 7
        db 0x6C                             ; i32.mul -> 42
        db 0x0B                             ; end
    wasm_len equ $ - wasm_mod
    msg_ok: db "[+] [OPT WASM-VM] Executed \\0asm v1 bytecode (6 * 7) -> 42!", 10
    len_ok: equ $ - msg_ok

section .bss
    vstack: resd 64

section .text
global _start
_start:
    lea rsi, [rel wasm_mod]
    cmp dword [rsi], 0x6D736100         ; "\0asm"
    jne .fail
    cmp dword [rsi + 4], 1              ; version 1
    jne .fail

    add rsi, 8                          ; code start
    lea rdi, [rel vstack]
    xor ecx, ecx                        ; stack pointer

.vm_lp:
    movzx eax, byte [rsi]
    inc rsi
    cmp al, 0x0B                        ; end
    je .done
    cmp al, 0x41                        ; i32.const (single-byte sleb128)
    je .op_const
    cmp al, 0x6A                        ; i32.add
    je .op_add
    cmp al, 0x6C                        ; i32.mul
    je .op_mul
    jmp .fail

.op_const:
    movsx eax, byte [rsi]
    inc rsi
    mov [rdi + rcx*4], eax
    inc ecx
    jmp .vm_lp

.op_add:
    dec ecx
    mov eax, [rdi + rcx*4]
    add [rdi + rcx*4 - 4], eax
    jmp .vm_lp

.op_mul:
    dec ecx
    mov eax, [rdi + rcx*4]
    imul eax, [rdi + rcx*4 - 4]
    mov [rdi + rcx*4 - 4], eax
    jmp .vm_lp

.done:
    cmp dword [rdi], 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
