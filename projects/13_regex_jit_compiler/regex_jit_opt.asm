; ==============================================================================
; projects/13_regex_jit_compiler/regex_jit_opt.asm
; Native x86-64 RWX JIT Pattern Compiler (compiles literal/'.' regex to machine code)
; ==============================================================================
; Byte-by-Byte Emitted x86-64 Machine Code (calling convention: rdi = text ptr):
;   literal 'c': 80 3F <c>        (cmp byte [rdi], c)
;                75 <rel8>        (jne .fail)
;                48 FF C7         (inc rdi)
;   wildcard '.':80 3F 00         (cmp byte [rdi], 0)
;                74 <rel8>        (je .fail)
;                48 FF C7         (inc rdi)
;   match ok:    B8 01 00 00 00   (mov eax, 1)
;                C3               (ret)
;   .fail:       31 C0            (xor eax, eax)
;                C3               (ret)
; ==============================================================================
%include "../common/io_helpers.inc"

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
    mov rax, [rsp]
    cmp rax, 3
    jl .usage
    mov r12, [rsp + 16]                 ; pattern
    mov r13, [rsp + 24]                 ; text

    ; Allocate 4KB RWX JIT page
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 4096
    mov edx, PROT_RWX
    mov r10d, MAP_PRIV_ANON
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .usage
    mov r14, rax                        ; r14 = jit_buf base
    mov rdi, rax                        ; rdi = emit cursor
    xor r15d, r15d                      ; patch count
    lea rbx, [rel fail_patches]

.compile_loop:
    mov al, [r12]
    test al, al
    jz .emit_epilogue

    cmp al, '.'
    je .emit_dot

    ; Literal char: cmp byte [rdi], al (80 3F al); jne fail (75 00); inc rdi (48 FF C7)
    mov byte [rdi], 0x80
    mov byte [rdi + 1], 0x3F
    mov [rdi + 2], al
    mov byte [rdi + 3], 0x75            ; jne rel8
    mov byte [rdi + 4], 0x00
    lea rax, [rdi + 4]
    mov [rbx + r15*8], rax
    inc r15
    mov byte [rdi + 5], 0x48
    mov byte [rdi + 6], 0xFF
    mov byte [rdi + 7], 0xC7
    add rdi, 8
    inc r12
    jmp .compile_loop

.emit_dot:
    ; Wildcard '.': cmp byte [rdi], 0 (80 3F 00); je fail (74 00); inc rdi (48 FF C7)
    mov dword [rdi], 0x74003F80         ; 80 3F 00 74
    mov byte [rdi + 4], 0x00
    lea rax, [rdi + 4]
    mov [rbx + r15*8], rax
    inc r15
    mov byte [rdi + 5], 0x48
    mov byte [rdi + 6], 0xFF
    mov byte [rdi + 7], 0xC7
    add rdi, 8
    inc r12
    jmp .compile_loop

.emit_epilogue:
    ; Success: mov eax, 1 (B8 01 00 00 00); ret (C3)
    mov byte [rdi], 0xB8
    mov dword [rdi + 1], 1
    mov byte [rdi + 5], 0xC3
    add rdi, 6

    ; .fail target at rdi: xor eax, eax (31 C0); ret (C3)
    mov r8, rdi
    mov word [rdi], 0xC031
    mov byte [rdi + 2], 0xC3

    ; Backpatch all Jcc rel8 displacements
    xor ecx, ecx
.patch_loop:
    cmp rcx, r15
    jge .run_jit
    mov rax, [rbx + rcx*8]              ; address of rel8 byte
    mov rdx, r8
    sub rdx, rax
    dec rdx                             ; rel8 = target - (patch_addr + 1)
    mov [rax], dl
    inc rcx
    jmp .patch_loop

.run_jit:
    mov rdi, r13                        ; arg1 = text pointer
    call r14                            ; execute JIT-compiled native machine code!
    push rax

    mov eax, SYS_MUNMAP
    mov rdi, r14
    mov esi, 4096
    syscall

    pop rax
    test eax, eax
    jz .no_match
    WRITE_FD STDOUT, msg_match, len_match
    EXIT_CODE 0

.no_match:
    WRITE_FD STDOUT, msg_nomatch, len_nomatch
    EXIT_CODE 1

.usage:
    EXIT_CODE 2
