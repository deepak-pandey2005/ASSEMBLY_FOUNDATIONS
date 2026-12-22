; ==============================================================================
; projects/13_regex_jit_compiler/regex_jit_opt.asm
; Native x86-64 RWX JIT Pattern Compiler (compiles literal/'.' regex to machine code)
; ==============================================================================
;
; CPU EXECUTION & JIT CODEGEN PIPELINE:
; +--------------------------------------------------------------------------+
; | 1. ALLOCATE EXECUTABLE PAGE (Ring-3 -> Ring-0 SYS_MMAP(9))               |
; |    mmap(0, 4096, PROT_RWX=7, MAP_PRIV_ANON=0x22, -1, 0) -> r14 = jit_buf |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. SINGLE-PASS JIT EMITTER (.compile_loop)                               |
; |    r12 = pattern ptr | rdi = JIT write cursor | fail_patches[r15] = &rel8|
; |    For each pattern char:                                                |
; |      literal 'c': 80 3F <c>  (cmp byte [rdi], c)                         |
; |                   75 <rel8>  (jne .fail) -> record &rel8 in fail_patches |
; |                   48 FF C7   (inc rdi)                                   |
; |      wildcard '.':80 3F 00   (cmp byte [rdi], 0)                         |
; |                   74 <rel8>  (je .fail)  -> record &rel8 in fail_patches |
; |                   48 FF C7   (inc rdi)                                   |
; |    Epilogue: B8 01 00 00 00 C3 (mov eax, 1; ret)                         |
; |    .fail:    31 C0 C3          (xor eax, eax; ret)  [r8 = .fail address] |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 3. BACKPATCH & EXECUTE NATIVE JIT CODE                                   |
; |    For each patch_addr in fail_patches[0..r15-1]:                        |
; |      *patch_addr = (int8_t)(r8 - (patch_addr + 1))                       |
; |    mov rdi, r13 (text) -> call r14 -> CPU executes JIT page directly!    |
; |    SYS_MUNMAP(11) frees 4KB RWX page -> exit 0 (match) or 1 (no match)   |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define PROT_RWX      7
%define MAP_PRIV_ANON 0x22

section .data
    msg_match:   db "[+] [OPT JIT] Pattern MATCHED via native RWX machine code!", 10
    len_match:   equ $ - msg_match
    msg_nomatch: db "[-] [OPT JIT] Pattern did not match.", 10
    len_nomatch: equ $ - msg_nomatch

section .bss
    fail_patches: resq 256              ; offsets of rel8 Jcc targets to patch

section .text
global _start

_start:
    mov rax, [rsp]                      ; rax = argc from Linux ELF stack top
    cmp rax, 3                          ; require: prog <pattern> <text>
    jl .usage                           ; updates RFLAGS (SF != OF)
    mov r12, [rsp + 16]                 ; r12 = argv[1] (regex pattern)
    mov r13, [rsp + 24]                 ; r13 = argv[2] (input text)

    ; Allocate 4KB RWX JIT page via SYS_MMAP(9)
    ; 32-bit writes (eax, edi, esi, edx, r10d, r9d) zero-extend upper 32 bits
    mov eax, SYS_MMAP                   ; rax = 9
    xor edi, edi                        ; rdi = 0 (let kernel choose virtual address)
    mov esi, 4096                       ; rsi = 1 page (4 KB)
    mov edx, PROT_RWX                   ; rdx = PROT_READ | PROT_WRITE | PROT_EXEC (7)
    mov r10d, MAP_PRIV_ANON             ; r10 = MAP_PRIVATE | MAP_ANONYMOUS (0x22)
    mov r8, -1                          ; r8 = -1 (no backing fd)
    xor r9d, r9d                        ; r9 = 0 (offset)
    syscall                             ; Ring-3 -> Ring-0; returns page VA or -errno
    cmp rax, -4095                      ; Linux syscall error range is [-4095, -1]
    jae .usage                          ; unsigned >= -4095u means mmap failed
    mov r14, rax                        ; r14 = jit_buf base address
    mov rdi, rax                        ; rdi = JIT emit cursor
    xor r15d, r15d                      ; r15 = 0 (patch count, zero-extended)
    lea rbx, [rel fail_patches]         ; rbx = patch table base

.compile_loop:
    mov al, [r12]                       ; fetch next pattern byte
    test al, al                         ; NUL terminator? (sets ZF)
    jz .emit_epilogue

    cmp al, '.'                         ; wildcard '.'?
    je .emit_dot

    ; Literal char: cmp byte [rdi], al (80 3F al); jne fail (75 00); inc rdi (48 FF C7)
    mov byte [rdi], 0x80                ; opcode: cmp r/m8, imm8
    mov byte [rdi + 1], 0x3F            ; ModRM: [rdi] (/7)
    mov [rdi + 2], al                   ; imm8 = literal character
    mov byte [rdi + 3], 0x75            ; opcode: jne rel8
    mov byte [rdi + 4], 0x00            ; placeholder for rel8 displacement
    lea rax, [rdi + 4]                  ; record address of rel8 byte
    mov [rbx + r15*8], rax              ; store in fail_patches[r15]
    inc r15                             ; patch_count++
    mov byte [rdi + 5], 0x48            ; REX.W prefix
    mov byte [rdi + 6], 0xFF            ; opcode: inc r/m64
    mov byte [rdi + 7], 0xC7            ; ModRM: rdi
    add rdi, 8                          ; advance JIT cursor by 8 bytes
    inc r12                             ; advance pattern cursor
    jmp .compile_loop

.emit_dot:
    ; Wildcard '.': cmp byte [rdi], 0 (80 3F 00); je fail (74 00); inc rdi (48 FF C7)
    mov dword [rdi], 0x74003F80         ; packed 4B store: 80 3F 00 74 (little-endian)
    mov byte [rdi + 4], 0x00            ; placeholder for je rel8 displacement
    lea rax, [rdi + 4]                  ; record address of rel8 byte
    mov [rbx + r15*8], rax
    inc r15
    mov byte [rdi + 5], 0x48            ; inc rdi (48 FF C7)
    mov byte [rdi + 6], 0xFF
    mov byte [rdi + 7], 0xC7
    add rdi, 8
    inc r12
    jmp .compile_loop

.emit_epilogue:
    ; Success return path: mov eax, 1 (B8 01 00 00 00); ret (C3)
    mov byte [rdi], 0xB8
    mov dword [rdi + 1], 1
    mov byte [rdi + 5], 0xC3
    add rdi, 6

    ; .fail target at rdi: xor eax, eax (31 C0); ret (C3)
    mov r8, rdi                         ; r8 = address of .fail stub
    mov word [rdi], 0xC031              ; packed 2B store: 31 C0 (xor eax, eax)
    mov byte [rdi + 2], 0xC3            ; ret

    ; Backpatch all Jcc rel8 displacements
    xor ecx, ecx                        ; rcx = patch index (0..r15-1)
.patch_loop:
    cmp rcx, r15                        ; all patches resolved?
    jge .run_jit
    mov rax, [rbx + rcx*8]              ; rax = address of rel8 byte
    mov rdx, r8                         ; rdx = .fail target address
    sub rdx, rax                        ; rdx = target - patch_addr
    dec rdx                             ; rel8 = target - (patch_addr + 1)
    mov [rax], dl                       ; write signed 8-bit displacement
    inc rcx
    jmp .patch_loop

.run_jit:
    mov rdi, r13                        ; System V ABI arg1: rdi = input text pointer
    call r14                            ; call JIT-compiled machine code in RWX page!
    push rax                            ; preserve JIT return value (1=match, 0=fail)

    ; Free RWX page via SYS_MUNMAP(11)
    mov eax, SYS_MUNMAP                 ; rax = 11
    mov rdi, r14                        ; rdi = jit_buf base
    mov esi, 4096                       ; rsi = 4KB
    syscall

    pop rax                             ; restore match result
    test eax, eax                       ; matched? (sets ZF)
    jz .no_match
    WRITE_FD STDOUT, msg_match, len_match
    EXIT_CODE 0

.no_match:
    WRITE_FD STDOUT, msg_nomatch, len_nomatch
    EXIT_CODE 1

.usage:
    EXIT_CODE 2
