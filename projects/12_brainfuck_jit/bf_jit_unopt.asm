; ==============================================================================
; projects/12_brainfuck_jit/bf_jit_unopt.asm
; Unoptimized Baseline: Pure Bytecode Interpreter (no JIT, no RLE coalescing)
; Contrast with bf_jit_opt.asm (Native x86-64 RWX JIT + RLE + [-] peephole)
; ==============================================================================
;
; CPU EXECUTION & INTERPRETER LOOP DIAGRAM:
; +--------------------------------------------------------------------------+
; | REGISTER ALLOCATION:                                                     |
; |   r14 = Brainfuck Instruction Pointer (IP) into src_buf / default_bf     |
; |   rbx = Data Tape Pointer (&tape[32768], centered in 64KB zeroed .bss)   |
; |   rbp = Bracket Stack Base (&bstack)                                     |
; |   r15 = Bracket Stack Depth (index of next free qword slot)              |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | FETCH-DECODE-EXECUTE LOOP (.interp_loop):                                |
; |   al = [r14] -> 7-way cmp/je branch chain (high branch-mispredict cost!) |
; |     '>' / '<' : inc/dec rbx (1 cell at a time, no RLE coalescing)        |
; |     '+' / '-' : inc/dec byte [rbx] (read-modify-write per char)          |
; |     '.'       : SYS_WRITE(1, rbx, 1) (Ring-3 -> Ring-0 syscall per char)  |
; |     '['       : if [rbx]==0 scan forward for ']'; else push r14 to bstack|
; |     ']'       : if [rbx]!=0 r14 = bstack[r15-1]; else pop bstack (r15--) |
; +--------------------------------------------------------------------------+

%include "../../lib/io.inc"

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
    mov r12, [rsp]                      ; r12 = argc from Linux ELF stack top
    cmp r12, 2                          ; RFLAGS updated for (argc - 2)
    jl .use_default                     ; if argc < 2, run built-in Hello World program
    mov r13, [rsp + 16]                 ; r13 = argv[1]
    cmp word [r13], 0x652D              ; compare 2 bytes against "-e" (little-endian: '-'=0x2D, 'e'=0x65)
    jne .read_file                      ; if not "-e", treat argv[1] as file path
    cmp r12, 3                          ; "-e" requires argv[2]
    jl .use_default
    mov r14, [rsp + 24]                 ; r14 = argv[2] (inline Brainfuck source)
    jmp .run_interp

.read_file:
    ; 32-bit writes (eax, edi, esi, edx) zero-extend upper 32 bits of 64-bit registers
    mov eax, SYS_OPEN                   ; rax = 2 (__NR_open)
    mov rdi, r13                        ; rdi = file path
    xor esi, esi                        ; rsi = O_RDONLY (0)
    xor edx, edx                        ; rdx = mode (0)
    syscall                             ; Ring-3 -> Ring-0; returns fd or -errno
    test eax, eax                       ; SF=1 if fd < 0
    js .err
    mov ebx, eax                        ; ebx = fd (zero-extended into rbx)
    mov eax, SYS_READ                   ; rax = 0 (__NR_read)
    mov edi, ebx                        ; rdi = fd
    lea rsi, [rel src_buf]              ; rsi = 32KB source buffer
    mov edx, 32767                      ; leave 1 byte for NUL terminator
    syscall
    mov r15, rax                        ; r15 = bytes read
    mov eax, SYS_CLOSE                  ; rax = 3 (__NR_close)
    mov edi, ebx                        ; rdi = fd
    syscall
    lea r14, [rel src_buf]              ; r14 = IP at start of source buffer
    mov byte [r14 + r15], 0             ; NUL-terminate source buffer
    jmp .run_interp

.use_default:
    lea r14, [rel default_bf]           ; r14 = IP at built-in Hello World source

.run_interp:
    WRITE_FD STDOUT, msg_hdr, len_hdr

    ; r14 = IP, rbx = tape pointer (centered at +32KB), rbp = bracket stack pointer
    lea rbx, [rel tape + 32768]
    lea rbp, [rel bstack]
    xor r15d, r15d                      ; r15 = 0 (bracket stack depth)

.interp_loop:
    mov al, [r14]                       ; fetch next Brainfuck opcode byte
    test al, al                         ; NUL terminator? (sets ZF)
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
    jmp .next                           ; ignore non-BF comment/whitespace chars

.op_right:
    inc rbx                             ; tape_ptr++
    jmp .next
.op_left:
    dec rbx                             ; tape_ptr--
    jmp .next
.op_inc:
    inc byte [rbx]                      ; (*tape_ptr)++ (8-bit wraparound)
    jmp .next
.op_dec:
    dec byte [rbx]                      ; (*tape_ptr)-- (8-bit wraparound)
    jmp .next
.op_out:
    mov eax, SYS_WRITE                  ; rax = 1 (__NR_write)
    mov edi, STDOUT                     ; rdi = 1
    mov rsi, rbx                        ; rsi = &(*tape_ptr)
    mov edx, 1                          ; rdx = 1 byte
    syscall                             ; Ring-3 -> Ring-0 per output byte
    jmp .next
.op_lb:
    cmp byte [rbx], 0                   ; *tape_ptr == 0? (sets ZF)
    jne .push_lb                        ; non-zero: enter loop and push '[' IP
    ; Scan forward for matching ']'
    mov ecx, 1                          ; ecx = bracket nesting depth
.scan_fwd:
    inc r14
    mov dl, [r14]
    test dl, dl
    jz .done
    cmp dl, '['
    jne .chk_rb
    inc ecx                             ; nested '[' -> depth++
    jmp .scan_fwd
.chk_rb:
    cmp dl, ']'
    jne .scan_fwd
    dec ecx                             ; matching ']' -> depth-- (updates ZF)
    jnz .scan_fwd
    jmp .next
.push_lb:
    mov [rbp + r15*8], r14              ; push IP of '[' onto bracket stack
    inc r15                             ; stack depth++
    jmp .next
.op_rb:
    test r15, r15                       ; guard against unmatched ']'
    jz .next
    cmp byte [rbx], 0                   ; *tape_ptr == 0?
    je .pop_rb                          ; zero: exit loop
    mov r14, [rbp + r15*8 - 8]          ; non-zero: jump IP back to matching '['
    jmp .next
.pop_rb:
    dec r15                             ; pop '[' from bracket stack
.next:
    inc r14                             ; IP++
    jmp .interp_loop

.done:
    WRITE_FD STDOUT, msg_end, len_end
    EXIT_CODE 0
.err:
    EXIT_CODE 1
