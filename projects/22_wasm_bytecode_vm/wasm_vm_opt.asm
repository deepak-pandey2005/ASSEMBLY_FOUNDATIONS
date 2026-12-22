; ==============================================================================
; projects/22_wasm_bytecode_vm/wasm_vm_opt.asm
; WebAssembly (\0asm v1) Stack-Machine Bytecode Interpreter in Pure Assembly
; Validates magic/version + executes: i32.const 6; i32.const 7; i32.mul; end -> 42
; ==============================================================================
; Byte-by-Byte WASM Binary Header (8 bytes) & Opcodes:
;   [0..3] 00 61 73 6D ("\0asm") | [4..7] 01 00 00 00 (version 1)
;   Opcodes: 0x41 = i32.const <sleb128> | 0x6A = i32.add | 0x6C = i32.mul | 0x0B = end
;
; CPU Execution & Virtual Operand Stack Dataflow:
;   +-----------------------------------------------------------------------+
;   | RSI (WASM PC) -> [00 61 73 6D | 01 00 00 00] Header Check -> RSI += 8 |
;   | RDI = &vstack[0], ECX = virtual stack pointer (sp = 0)                |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | Fetch-Decode-Execute Loop (.vm_lp):                                   |
;   |   1. 0x41 0x06 (i32.const 6) -> movsx eax, 6; vstack[0]=6; sp=1       |
;   |   2. 0x41 0x07 (i32.const 7) -> movsx eax, 7; vstack[1]=7; sp=2       |
;   |   3. 0x6C      (i32.mul)     -> sp=1; eax=vstack[1];                  |
;   |                                 imul eax, vstack[0]; vstack[0]=42     |
;   |   4. 0x0B      (end)         -> cmp dword [RDI], 42 -> SYS_WRITE      |
;   +-----------------------------------------------------------------------+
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
    vstack: resd 64                     ; 64 x 32-bit (256B) virtual WASM operand stack

section .text
global _start
_start:
    lea rsi, [rel wasm_mod]             ; RSI = RIP-relative pointer to WASM module bytes
    cmp dword [rsi], 0x6D736100         ; "\0asm" (little-endian 0x00,'a','s','m')
    jne .fail                           ; Abort if ZF=0 (invalid WASM magic)
    cmp dword [rsi + 4], 1              ; version 1 (0x00000001)
    jne .fail                           ; Abort if unsupported WASM version

    add rsi, 8                          ; code start (advance WASM PC past 8-byte header)
    lea rdi, [rel vstack]               ; RDI = base pointer of 32-bit operand stack
    xor ecx, ecx                        ; stack pointer sp = 0 (zero-extends RCX[63:32]=0)

.vm_lp:
    movzx eax, byte [rsi]               ; Fetch 1-byte opcode at [RSI], zero-extend into EAX/RAX
    inc rsi                             ; Advance WASM bytecode PC by 1
    cmp al, 0x0B                        ; end (updates ZF/CF/SF/OF)
    je .done
    cmp al, 0x41                        ; i32.const (single-byte sleb128)
    je .op_const
    cmp al, 0x6A                        ; i32.add
    je .op_add
    cmp al, 0x6C                        ; i32.mul
    je .op_mul
    jmp .fail                           ; Unknown opcode -> trap

.op_const:
    movsx eax, byte [rsi]               ; Sign-extend 8-bit sleb128 immediate into 32-bit EAX
    inc rsi                             ; Advance WASM PC past immediate byte
    mov [rdi + rcx*4], eax              ; Push i32 onto vstack[sp] (SIB scaled index * 4)
    inc ecx                             ; sp++
    jmp .vm_lp

.op_add:
    dec ecx                             ; Pop top: sp-- (points to RHS operand)
    mov eax, [rdi + rcx*4]              ; EAX = vstack[sp] (RHS)
    add [rdi + rcx*4 - 4], eax          ; vstack[sp-1] += EAX (in-place read-modify-write on LHS)
    jmp .vm_lp

.op_mul:
    dec ecx                             ; Pop top: sp-- (points to RHS operand)
    mov eax, [rdi + rcx*4]              ; EAX = vstack[sp] (RHS)
    imul eax, [rdi + rcx*4 - 4]         ; Signed 32-bit multiply: EAX = EAX * vstack[sp-1]
    mov [rdi + rcx*4 - 4], eax          ; Store 32-bit product back into vstack[sp-1] (new TOS)
    jmp .vm_lp

.done:
    cmp dword [rdi], 42                 ; Check vstack[0] == 42 (6 * 7)
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
