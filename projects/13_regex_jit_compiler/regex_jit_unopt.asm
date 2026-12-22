; ==============================================================================
; projects/13_regex_jit_compiler/regex_jit_unopt.asm
; Unoptimized Baseline: Backtracking Pattern Matcher (supports literal, '.', '*')
; Usage: ./regex_jit_unopt <pattern> <text>  (exit 0 = match, exit 1 = no match)
; ==============================================================================
;
; CPU EXECUTION & RECURSIVE BACKTRACKING DIAGRAM:
; +--------------------------------------------------------------------------+
; | SYSTEM V AMD64 RECURSIVE CALL FLOW: match_here(rdi = pat, rsi = text)    |
; |                                                                          |
; |   [pat[0] == '\0'] ---> return eax = 1 (MATCH)                           |
; |          |                                                               |
; |          v                                                               |
; |   [pat[1] == '*']  ---> .match_star:                                     |
; |          |                1) push rdi, rsi; call match_here(pat+2, text) |
; |          |                   (stack frame: 16B saved regs + 8B ret addr) |
; |          |                2) if 0 & text[0] matches pat[0]:              |
; |          |                   inc rsi; loop .match_star (greedy/lazy)     |
; |          v                                                               |
; |   [literal / '.']  ---> if text[0]=='\0' or mismatch: return eax = 0     |
; |                         else: inc rdi; inc rsi; jmp match_here (tail-opt)|
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

section .data
    msg_match:   db "[+] [UNOPT] Pattern MATCHED!", 10
    len_match:   equ $ - msg_match
    msg_nomatch: db "[-] [UNOPT] Pattern did not match.", 10
    len_nomatch: equ $ - msg_nomatch

section .text
global _start

_start:
    mov rax, [rsp]                      ; rax = argc from Linux ELF stack top
    cmp rax, 3                          ; require: prog <pattern> <text>
    jl .usage
    mov rdi, [rsp + 16]                 ; rdi = argv[1] (pattern)
    mov rsi, [rsp + 24]                 ; rsi = argv[2] (text)
    call match_here                     ; returns 1 (match) or 0 (no match) in eax
    test eax, eax                       ; sets ZF=1 if eax == 0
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
    cmp byte [rdi], 0                   ; end of pattern? (sets ZF)
    jne .chk_star
    mov eax, 1                          ; 32-bit write zero-extends rax -> return 1
    ret
.chk_star:
    cmp byte [rdi + 1], '*'             ; lookahead for Kleene star quantifier
    je .match_star
    mov al, [rsi]                       ; load current text char
    test al, al                         ; end of text? (sets ZF)
    jz .fail
    cmp byte [rdi], '.'                 ; wildcard '.' matches any non-NUL char
    je .adv
    cmp al, [rdi]                       ; literal character comparison
    jne .fail
.adv:
    inc rdi                             ; pat++
    inc rsi                             ; text++
    jmp match_here                      ; tail-call recursion (no stack frame growth)

.match_star:
    ; Try 0 occurrences first: match_here(pat + 2, text)
    push rdi                            ; save pat across recursive call
    push rsi                            ; save text across recursive call
    add rdi, 2                          ; skip "<char>*"
    call match_here                     ; recursive backtracking probe
    pop rsi                             ; restore text
    pop rdi                             ; restore pat
    test eax, eax                       ; did suffix match?
    jnz .ok
    ; Consume 1 char if matches pat[0]
    mov al, [rsi]
    test al, al                         ; end of text -> cannot consume more
    jz .fail
    cmp byte [rdi], '.'
    je .star_adv
    cmp al, [rdi]
    jne .fail
.star_adv:
    inc rsi                             ; advance text by 1 char and retry
    jmp .match_star

.ok:
    mov eax, 1                          ; return 1 (zero-extended)
    ret
.fail:
    xor eax, eax                        ; return 0 (zero-extended)
    ret
