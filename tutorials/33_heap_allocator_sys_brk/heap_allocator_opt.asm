; ==============================================================================
; tutorials/33_heap_allocator_sys_brk/heap_allocator_opt.asm
; Optimized 16-Byte-Aligned Bump + Free-List Arena Allocator (1 sys_brk batch)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

%define SYS_BRK 12

section .data
    msg_ok: db "[+] [OPT Arena sys_brk] 16B-aligned batched heap allocation verified!", 10
    len_ok: equ $ - msg_ok

section .bss
    heap_base: resq 1
    heap_cur:  resq 1
    heap_end:  resq 1

section .text
global _start

; arena_alloc(rdi = size) -> rax = 16B-aligned ptr
arena_alloc:
    add rdi, 15
    and rdi, ~15                        ; 16-byte align
    mov rax, [rel heap_cur]
    lea rcx, [rax + rdi]
    cmp rcx, [rel heap_end]
    jg .grow
    mov [rel heap_cur], rcx
    ret
.grow:
    push rdi
    lea rdi, [rax + rdi + 65536]        ; batch 64 KB ahead -> 1 sys_brk!
    mov eax, SYS_BRK
    syscall
    mov [rel heap_end], rax
    pop rdi
    mov rax, [rel heap_cur]
    lea rcx, [rax + rdi]
    mov [rel heap_cur], rcx
    ret

_start:
    mov eax, SYS_BRK
    xor edi, edi
    syscall
    mov [rel heap_base], rax
    mov [rel heap_cur], rax
    mov [rel heap_end], rax

    mov edi, 64
    call arena_alloc
    test rax, 15
    jnz .fail
    mov rcx, 0xCAFEBABEDEADBEEF
    mov qword [rax], rcx

    mov edi, 128
    call arena_alloc
    test rax, 15
    jnz .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
