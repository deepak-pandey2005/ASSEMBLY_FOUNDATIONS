; ==============================================================================
; projects/13_regex_jit_compiler/regex_jit_unopt.asm
; Unoptimized Baseline: Backtracking Pattern Matcher (supports literal, '.', '*')
; Usage: ./regex_jit_unopt <pattern> <text>  (exit 0 = match, exit 1 = no match)
; ==============================================================================
%include "../common/io_helpers.inc"

section .data
    msg_match:   db "[+] [UNOPT] Pattern MATCHED!", 10
    len_match:   equ $ - msg_match
    msg_nomatch: db "[-] [UNOPT] Pattern did not match.", 10
    len_nomatch: equ $ - msg_nomatch

section .text
global _start

_start:
    mov rax, [rsp]
    cmp rax, 3
    jl .usage
    mov rdi, [rsp + 16]                 ; pattern
    mov rsi, [rsp + 24]                 ; text
    call match_here
    test eax, eax
    jz .no_match
    WRITE_FD STDOUT, msg_match, len_match
    EXIT_CODE 0
.no_match:
    WRITE_FD STDOUT, msg_nomatch, len_nomatch
    EXIT_CODE 1
.usage:
    EXIT_CODE 2

; match_here(rdi = pat, rsi = text) -> eax (1=match, 0=no)
match_here:
    cmp byte [rdi], 0
    jne .chk_star
    mov eax, 1
    ret
.chk_star:
    cmp byte [rdi + 1], '*'
    je .match_star
    mov al, [rsi]
    test al, al
    jz .fail
    cmp byte [rdi], '.'
    je .adv
    cmp al, [rdi]
    jne .fail
.adv:
    inc rdi
    inc rsi
    jmp match_here

.match_star:
    ; Try 0 occurrences first: match_here(pat + 2, text)
    push rdi
    push rsi
    add rdi, 2
    call match_here
    pop rsi
    pop rdi
    test eax, eax
    jnz .ok
    ; Consume 1 char if matches pat[0]
    mov al, [rsi]
    test al, al
    jz .fail
    cmp byte [rdi], '.'
    je .star_adv
    cmp al, [rdi]
    jne .fail
.star_adv:
    inc rsi
    jmp .match_star

.ok:
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret
