; ==============================================================================
; projects/12_brainfuck_jit/bf_jit_unopt.asm
; Unoptimized Baseline: Pure Bytecode Interpreter (no JIT, no RLE coalescing)
; Contrast with bf_jit_opt.asm (Native x86-64 RWX JIT + RLE + [-] peephole)
; ==============================================================================

%include "../common/io_helpers.inc"

BITS 64
default rel
global _start

section .rodata
    default_bf:
        db "++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++.", 10, 0
    msg_hdr: db "-------------------- INTERPRETER OUTPUT --------------------", 10
    len_hdr: equ $ - msg_hdr
    msg_end: db 10, "------------------------------------------------------------", 10
    len_end: equ $ - msg_end

section .bss
    src_buf: resb 32768
    tape:    resb 65536
    bstack:  resq 2048

section .text
_start:
    mov r12, [rsp]                      ; argc
    cmp r12, 2
    jl .use_default
    mov r13, [rsp + 16]                 ; argv[1]
    cmp word [r13], 0x652D              ; "-e"
    jne .read_file
    cmp r12, 3
    jl .use_default
    mov r14, [rsp + 24]                 ; argv[2]
    jmp .run_interp

.read_file:
    mov eax, SYS_OPEN
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov ebx, eax
    mov eax, SYS_READ
    mov edi, ebx
    lea rsi, [rel src_buf]
    mov edx, 32767
    syscall
    mov r15, rax
    mov eax, SYS_CLOSE
    mov edi, ebx
    syscall
    lea r14, [rel src_buf]
    mov byte [r14 + r15], 0
    jmp .run_interp

.use_default:
    lea r14, [rel default_bf]

.run_interp:
    WRITE_FD STDOUT, msg_hdr, len_hdr

    ; r14 = IP, rbx = tape pointer, rbp = bracket stack pointer
    lea rbx, [rel tape + 32768]
    lea rbp, [rel bstack]
    xor r15d, r15d                      ; stack depth

.interp_loop:
    mov al, [r14]
    test al, al
    jz .done

    cmp al, '>'
    je .op_right
    cmp al, '<'
    je .op_left
    cmp al, '+'
    je .op_inc
    cmp al, '-'
    je .op_dec
    cmp al, '.'
    je .op_out
    cmp al, '['
    je .op_lb
    cmp al, ']'
    je .op_rb
    jmp .next

.op_right:
    inc rbx
    jmp .next
.op_left:
    dec rbx
    jmp .next
.op_inc:
    inc byte [rbx]
    jmp .next
.op_dec:
    dec byte [rbx]
    jmp .next
.op_out:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    mov rsi, rbx
    mov edx, 1
    syscall
    jmp .next
.op_lb:
    cmp byte [rbx], 0
    jne .push_lb
    ; Scan forward for matching ']'
    mov ecx, 1
.scan_fwd:
    inc r14
    mov dl, [r14]
    test dl, dl
    jz .done
    cmp dl, '['
    jne .chk_rb
    inc ecx
    jmp .scan_fwd
.chk_rb:
    cmp dl, ']'
    jne .scan_fwd
    dec ecx
    jnz .scan_fwd
    jmp .next
.push_lb:
    mov [rbp + r15*8], r14
    inc r15
    jmp .next
.op_rb:
    test r15, r15
    jz .next
    cmp byte [rbx], 0
    je .pop_rb
    mov r14, [rbp + r15*8 - 8]
    jmp .next
.pop_rb:
    dec r15
.next:
    inc r14
    jmp .interp_loop

.done:
    WRITE_FD STDOUT, msg_end, len_end
    EXIT_CODE 0
.err:
    EXIT_CODE 1
