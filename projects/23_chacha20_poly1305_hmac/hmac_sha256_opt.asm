; ==============================================================================
; projects/23_chacha20_poly1305_hmac/hmac_sha256_opt.asm
; Pure x86-64 RFC 4231 HMAC-SHA256 (verified against Test Case 2: "Jefe")
; ==============================================================================
%include "../../lib/io.inc"

section .data
    hmac_key: db "Jefe"                 ; 4 bytes
    hmac_msg: db "what do ya want for nothing?" ; 28 bytes
    exp_mac:  db 0x5b,0xdc,0xc1,0x46,0xbf,0x60,0x75,0x4e,0x6a,0x04,0x24,0x26,0x08,0x95,0x75,0xc7
              db 0x5a,0x00,0x3f,0x08,0x9d,0x27,0x39,0x83,0x9d,0xec,0x58,0xb9,0x64,0xec,0x38,0x43
    msg_ok:   db "[+] [OPT HMAC-SHA256] RFC 4231 Test Case 2 ('Jefe') verified!", 10
    len_ok:   equ $ - msg_ok

    align 4
    init_H:
        dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
        dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    K_tbl:
        dd 0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5
        dd 0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174
        dd 0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da
        dd 0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967
        dd 0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85
        dd 0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070
        dd 0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3
        dd 0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2

section .bss
    alignb 32
    ipad_blk: resb 128                  ; 64B ipad + up to 64B padded msg
    opad_blk: resb 128                  ; 64B opad + 32B inner hash + pad
    state_H:  resd 8
    W_sched:  resd 64
    inner_h:  resb 32
    outer_h:  resb 32

section .text
global _start

; sha256_hash(rsi = buf, rcx = byte_len <= 96, rdi = out_32B)
; Note: buf must have >= 128 bytes capacity for in-place padding!
sha256_hash:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdi                            ; [rsp] = out_32B

    ; Init state_H
    lea r8, [rel init_H]
    lea r9, [rel state_H]
    mov eax, 8
.ih:
    mov edx, [r8 + rax*4 - 4]
    mov [r9 + rax*4 - 4], edx
    dec eax
    jnz .ih

    ; Pad buf[0..rcx-1]
    mov byte [rsi + rcx], 0x80
    lea rax, [rcx + 1]
    mov rdx, 56
    cmp rax, 56
    jle .zpad
    mov rdx, 120
.zpad:
    cmp rax, rdx
    jge .plen
    mov byte [rsi + rax], 0
    inc rax
    jmp .zpad
.plen:
    mov rbx, rcx
    shl rbx, 3
    bswap rbx
    mov [rsi + rax], rbx
    add rax, 8
    shr rax, 6                          ; block count (1 or 2)
    mov rbp, rax

.blk_lp:
    test rbp, rbp
    jz .done_h
    lea rdi, [rel W_sched]
    xor ecx, ecx
.w0:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jl .w0
.w16:
    mov eax, [rdi + rcx*4 - 60]
    rorx edx, eax, 7
    rorx ebx, eax, 18
    xor edx, ebx
    shr eax, 3
    xor edx, eax
    mov eax, [rdi + rcx*4 - 8]
    rorx ebx, eax, 17
    rorx r8d, eax, 19
    xor ebx, r8d
    shr eax, 10
    xor ebx, eax
    mov eax, [rdi + rcx*4 - 64]
    add eax, edx
    add eax, [rdi + rcx*4 - 28]
    add eax, ebx
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 64
    jl .w16

    push rsi
    push rbp
    lea r9, [rel state_H]
    mov r8d,  [r9 + 0]
    mov r9d,  [r9 + 4]
    lea rax, [rel state_H]
    mov r10d, [rax + 8]
    mov r11d, [rax + 12]
    mov r12d, [rax + 16]
    mov r13d, [rax + 20]
    mov r14d, [rax + 24]
    mov r15d, [rax + 28]
    lea rsi, [rel K_tbl]

    xor ecx, ecx
.r_lp:
    rorx eax, r12d, 6
    rorx ebx, r12d, 11
    xor  eax, ebx
    rorx ebx, r12d, 25
    xor  eax, ebx
    mov  ebx, r12d
    and  ebx, r13d
    mov  edx, r12d
    not  edx
    and  edx, r14d
    xor  ebx, edx
    add  eax, r15d
    add  eax, ebx
    add  eax, [rsi + rcx*4]
    add  eax, [rdi + rcx*4]             ; T1
    push rax

    rorx ebx, r8d, 2
    rorx edx, r8d, 13
    xor  ebx, edx
    rorx edx, r8d, 22
    xor  ebx, edx
    mov  edx, r8d
    and  edx, r9d
    push rcx
    mov  ecx, r8d
    or   ecx, r9d
    and  ecx, r10d
    or   edx, ecx
    pop  rcx
    add  ebx, edx                       ; T2
    pop  rax                            ; T1

    mov r15d, r14d
    mov r14d, r13d
    mov r13d, r12d
    lea r12d, [r11d + eax]
    mov r11d, r10d
    mov r10d, r9d
    mov r9d,  r8d
    lea r8d,  [eax + ebx]

    inc ecx
    cmp ecx, 64
    jl .r_lp

    lea rax, [rel state_H]
    add [rax + 0],  r8d
    add [rax + 4],  r9d
    add [rax + 8],  r10d
    add [rax + 12], r11d
    add [rax + 16], r12d
    add [rax + 20], r13d
    add [rax + 24], r14d
    add [rax + 28], r15d

    pop rbp
    pop rsi
    add rsi, 64
    dec rbp
    jmp .blk_lp

.done_h:
    pop rdi                             ; out_32B
    lea rsi, [rel state_H]
    xor ecx, ecx
.out_be:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 8
    jl .out_be

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

_start:
    ; 1. Build 64B ipad (key ^ 0x36) & opad (key ^ 0x5c)
    lea rdi, [rel ipad_blk]
    mov al, 0x36
    mov ecx, 64
    rep stosb
    lea rdi, [rel opad_blk]
    mov al, 0x5c
    mov ecx, 64
    rep stosb

    lea rsi, [rel hmac_key]
    lea r8,  [rel ipad_blk]
    lea r9,  [rel opad_blk]
    xor ecx, ecx
.xk:
    mov al, [rsi + rcx]
    xor [r8 + rcx], al
    xor [r9 + rcx], al
    inc ecx
    cmp ecx, 4
    jl .xk

    ; 2. Append 28-byte msg after ipad -> 92 bytes -> SHA256 -> inner_h
    lea rsi, [rel hmac_msg]
    lea rdi, [rel ipad_blk + 64]
    mov ecx, 28
    rep movsb

    lea rsi, [rel ipad_blk]
    mov ecx, 92
    lea rdi, [rel inner_h]
    call sha256_hash

    ; 3. Append 32-byte inner_h after opad -> 96 bytes -> SHA256 -> outer_h
    lea rsi, [rel inner_h]
    lea rdi, [rel opad_blk + 64]
    mov ecx, 32
    rep movsb

    lea rsi, [rel opad_blk]
    mov ecx, 96
    lea rdi, [rel outer_h]
    call sha256_hash

    ; 4. Verify outer_h == exp_mac (32 bytes via AVX2 vpcmpeqb)
    vmovdqu ymm0, [rel outer_h]
    vpcmpeqb ymm0, ymm0, [rel exp_mac]
    vpmovmskb eax, ymm0
    vzeroupper
    cmp eax, -1
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
