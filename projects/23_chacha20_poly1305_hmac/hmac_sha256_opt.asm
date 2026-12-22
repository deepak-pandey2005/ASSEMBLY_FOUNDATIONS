; ==============================================================================
; projects/23_chacha20_poly1305_hmac/hmac_sha256_opt.asm
; Pure x86-64 RFC 4231 HMAC-SHA256 (verified against Test Case 2: "Jefe")
;
; CPU Execution & HMAC-SHA256 / BMI2 / AVX2 Dataflow:
;   +-----------------------------------------------------------------------+
;   | 1. Key Padding (_start):                                              |
;   |    ipad_blk[0..63] = 0x36 (rep stosb) ^ "Jefe"                        |
;   |    opad_blk[0..63] = 0x5C (rep stosb) ^ "Jefe"                        |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 2. Inner Hash: SHA256(ipad_blk[0..63] || hmac_msg[0..27]) -> 92B      |
;   |    In-place FIPS 180-4 pad -> 2 x 64B blocks (128B) -> inner_h (32B)  |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 3. Outer Hash: SHA256(opad_blk[0..63] || inner_h[0..31]) -> 96B       |
;   |    In-place pad -> 2 x 64B blocks -> outer_h (32B)                    |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 4. SHA-256 Compression Core (sha256_hash):                            |
;   |    W_sched[0..15] = bswap32(block) | W[16..63] via BMI2 RORX          |
;   |    Working vars (a..h) = (R8D..R15D) across 64 rounds (.r_lp)         |
;   |    BMI2 RORX rotates without touching RFLAGS (avoids false deps!)     |
;   |    AVX2 Verify: YMM0 = outer_h --vpcmpeqb--> exp_mac -> EAX == -1     |
;   +-----------------------------------------------------------------------+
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
    init_H:                             ; SHA-256 initial hash values (fractional parts of sqrt(primes 2..19))
        dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
        dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    K_tbl:                              ; 64 SHA-256 round constants (fractional parts of cbrt(primes 2..311))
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
    state_H:  resd 8                    ; 8 x 32-bit running digest state H0..H7
    W_sched:  resd 64                   ; 64 x 32-bit expanded message schedule W[0..63]
    inner_h:  resb 32                   ; 32-byte inner SHA-256 digest
    outer_h:  resb 32                   ; 32-byte final HMAC-SHA256 digest

section .text
global _start

; sha256_hash(rsi = buf, rcx = byte_len <= 96, rdi = out_32B)
; Note: buf must have >= 128 bytes capacity for in-place padding!
sha256_hash:
    push rbx                            ; Save callee-saved registers on hardware stack
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdi                            ; [rsp] = out_32B

    ; Init state_H
    lea r8, [rel init_H]                ; R8 = &init_H[0]
    lea r9, [rel state_H]               ; R9 = &state_H[0]
    mov eax, 8                          ; Copy 8 dwords (H0..H7)
.ih:
    mov edx, [r8 + rax*4 - 4]           ; Load H[i-1] from .data
    mov [r9 + rax*4 - 4], edx           ; Store into state_H[i-1] in .bss
    dec eax                             ; Decrement counter; sets ZF=1 when 0
    jnz .ih

    ; Pad buf[0..rcx-1]
    mov byte [rsi + rcx], 0x80          ; Append mandatory 0x80 ('1' bit followed by seven '0' bits)
    lea rax, [rcx + 1]                  ; RAX = current padded byte length
    mov rdx, 56                         ; Target offset for 64-bit length if message fits in 1 block (<=55B)
    cmp rax, 56
    jle .zpad
    mov rdx, 120                        ; Otherwise target offset 120 (2nd 64B block: 128 - 8)
.zpad:
    cmp rax, rdx                        ; Zero-pad until 8 bytes before block boundary
    jge .plen
    mov byte [rsi + rax], 0
    inc rax
    jmp .zpad
.plen:
    mov rbx, rcx                        ; RBX = original byte_len
    shl rbx, 3                          ; RBX = bit_len = byte_len * 8
    bswap rbx                           ; Convert 64-bit bit_len to big-endian (SHA-256 spec)
    mov [rsi + rax], rbx                ; Append 8-byte big-endian bit length
    add rax, 8                          ; Total padded length (64 or 128 bytes)
    shr rax, 6                          ; block count (1 or 2) = total_bytes / 64
    mov rbp, rax                        ; RBP = remaining 64-byte block count

.blk_lp:
    test rbp, rbp                       ; All 64-byte blocks processed?
    jz .done_h
    lea rdi, [rel W_sched]              ; RDI = &W_sched[0]
    xor ecx, ecx                        ; ECX = schedule word index t = 0
.w0:
    mov eax, [rsi + rcx*4]              ; Load 4-byte chunk from current 64B block
    bswap eax                           ; Convert little-endian x86 dword -> big-endian SHA-256 word
    mov [rdi + rcx*4], eax              ; W[t] = big-endian word
    inc ecx
    cmp ecx, 16                         ; First 16 words W[0..15] come directly from message block
    jl .w0
.w16:
    ; W[t] = sigma1(W[t-2]) + W[t-7] + sigma0(W[t-15]) + W[t-16]
    mov eax, [rdi + rcx*4 - 60]         ; EAX = W[t-15] (15 * 4 = 60 bytes back)
    rorx edx, eax, 7                    ; BMI2: EDX = ROTR(W[t-15], 7), RFLAGS untouched
    rorx ebx, eax, 18                   ; BMI2: EBX = ROTR(W[t-15], 18), RFLAGS untouched
    xor edx, ebx                        ; EDX = ROTR7 ^ ROTR18
    shr eax, 3                          ; EAX = W[t-15] >> 3
    xor edx, eax                        ; EDX = sigma0(W[t-15])
    mov eax, [rdi + rcx*4 - 8]          ; EAX = W[t-2] (2 * 4 = 8 bytes back)
    rorx ebx, eax, 17                   ; BMI2: EBX = ROTR(W[t-2], 17)
    rorx r8d, eax, 19                   ; BMI2: R8D = ROTR(W[t-2], 19)
    xor ebx, r8d                        ; EBX = ROTR17 ^ ROTR19
    shr eax, 10                         ; EAX = W[t-2] >> 10
    xor ebx, eax                        ; EBX = sigma1(W[t-2])
    mov eax, [rdi + rcx*4 - 64]         ; EAX = W[t-16]
    add eax, edx                        ; EAX += sigma0(W[t-15])
    add eax, [rdi + rcx*4 - 28]         ; EAX += W[t-7]
    add eax, ebx                        ; EAX += sigma1(W[t-2])
    mov [rdi + rcx*4], eax              ; Store expanded W[t]
    inc ecx
    cmp ecx, 64                         ; Expand W[16..63]
    jl .w16

    push rsi                            ; Save block pointer
    push rbp                            ; Save remaining block count
    lea r9, [rel state_H]               ; Load working variables a..h into R8D..R15D
    mov r8d,  [r9 + 0]                  ; R8D  = a
    mov r9d,  [r9 + 4]                  ; R9D  = b (overwrites R9 base pointer!)
    lea rax, [rel state_H]              ; Reload &state_H into RAX since R9 now holds b
    mov r10d, [rax + 8]                 ; R10D = c
    mov r11d, [rax + 12]                ; R11D = d
    mov r12d, [rax + 16]                ; R12D = e
    mov r13d, [rax + 20]                ; R13D = f
    mov r14d, [rax + 24]                ; R14D = g
    mov r15d, [rax + 28]                ; R15D = h
    lea rsi, [rel K_tbl]                ; RSI = &K_tbl[0]

    xor ecx, ecx                        ; Round index t = 0..63
.r_lp:
    ; Compute Sigma1(e) = ROTR(e,6) ^ ROTR(e,11) ^ ROTR(e,25)
    rorx eax, r12d, 6
    rorx ebx, r12d, 11
    xor  eax, ebx
    rorx ebx, r12d, 25
    xor  eax, ebx
    ; Compute Ch(e,f,g) = (e & f) ^ (~e & g)
    mov  ebx, r12d
    and  ebx, r13d
    mov  edx, r12d
    not  edx
    and  edx, r14d
    xor  ebx, edx
    ; T1 = h + Sigma1(e) + Ch(e,f,g) + K[t] + W[t]
    add  eax, r15d
    add  eax, ebx
    add  eax, [rsi + rcx*4]
    add  eax, [rdi + rcx*4]             ; T1
    push rax                            ; Spill T1 onto stack while computing T2

    ; Compute Sigma0(a) = ROTR(a,2) ^ ROTR(a,13) ^ ROTR(a,22)
    rorx ebx, r8d, 2
    rorx edx, r8d, 13
    xor  ebx, edx
    rorx edx, r8d, 22
    xor  ebx, edx
    ; Compute Maj(a,b,c) = (a & b) | ((a | b) & c)
    mov  edx, r8d
    and  edx, r9d
    push rcx                            ; Temporarily free ECX to compute Maj
    mov  ecx, r8d
    or   ecx, r9d
    and  ecx, r10d
    or   edx, ecx
    pop  rcx                            ; Restore round counter ECX
    add  ebx, edx                       ; T2 = Sigma0(a) + Maj(a,b,c)
    pop  rax                            ; T1

    ; Shift working state: h=g, g=f, f=e, e=d+T1, d=c, c=b, b=a, a=T1+T2
    mov r15d, r14d
    mov r14d, r13d
    mov r13d, r12d
    lea r12d, [r11d + eax]              ; e = d + T1 (32-bit AGU add, zero-extends R12)
    mov r11d, r10d
    mov r10d, r9d
    mov r9d,  r8d
    lea r8d,  [eax + ebx]               ; a = T1 + T2 (32-bit AGU add, zero-extends R8)

    inc ecx                             ; t++
    cmp ecx, 64
    jl .r_lp

    ; Feed-forward: state_H[0..7] += (a..h)
    lea rax, [rel state_H]
    add [rax + 0],  r8d
    add [rax + 4],  r9d
    add [rax + 8],  r10d
    add [rax + 12], r11d
    add [rax + 16], r12d
    add [rax + 20], r13d
    add [rax + 24], r14d
    add [rax + 28], r15d

    pop rbp                             ; Restore remaining block count
    pop rsi                             ; Restore block pointer
    add rsi, 64                         ; Advance to next 64-byte block
    dec rbp
    jmp .blk_lp

.done_h:
    pop rdi                             ; out_32B
    lea rsi, [rel state_H]
    xor ecx, ecx
.out_be:
    mov eax, [rsi + rcx*4]              ; Load 32-bit digest word
    bswap eax                           ; Convert to big-endian byte order for output
    mov [rdi + rcx*4], eax              ; Write 4 bytes to out_32B
    inc ecx
    cmp ecx, 8
    jl .out_be

    pop r15                             ; Restore callee-saved registers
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
    rep stosb                           ; Fill ipad_blk[0..63] with 0x36
    lea rdi, [rel opad_blk]
    mov al, 0x5c
    mov ecx, 64
    rep stosb                           ; Fill opad_blk[0..63] with 0x5C

    lea rsi, [rel hmac_key]             ; RSI = &"Jefe"
    lea r8,  [rel ipad_blk]
    lea r9,  [rel opad_blk]
    xor ecx, ecx
.xk:
    mov al, [rsi + rcx]                 ; Load key byte i
    xor [r8 + rcx], al                  ; ipad_blk[i] ^= key[i]
    xor [r9 + rcx], al                  ; opad_blk[i] ^= key[i]
    inc ecx
    cmp ecx, 4                          ; Key length = 4 bytes
    jl .xk

    ; 2. Append 28-byte msg after ipad -> 92 bytes -> SHA256 -> inner_h
    lea rsi, [rel hmac_msg]
    lea rdi, [rel ipad_blk + 64]
    mov ecx, 28
    rep movsb                           ; Copy 28B message right after 64B ipad

    lea rsi, [rel ipad_blk]
    mov ecx, 92                         ; 64B ipad + 28B msg = 92B
    lea rdi, [rel inner_h]
    call sha256_hash                    ; inner_h = SHA256(ipad || msg)

    ; 3. Append 32-byte inner_h after opad -> 96 bytes -> SHA256 -> outer_h
    lea rsi, [rel inner_h]
    lea rdi, [rel opad_blk + 64]
    mov ecx, 32
    rep movsb                           ; Copy 32B inner digest right after 64B opad

    lea rsi, [rel opad_blk]
    mov ecx, 96                         ; 64B opad + 32B inner_h = 96B
    lea rdi, [rel outer_h]
    call sha256_hash                    ; outer_h = SHA256(opad || inner_h)

    ; 4. Verify outer_h == exp_mac (32 bytes via AVX2 vpcmpeqb)
    vmovdqu ymm0, [rel outer_h]         ; Unaligned 256-bit load of computed 32B HMAC
    vpcmpeqb ymm0, ymm0, [rel exp_mac]  ; Parallel 32-byte equality check against RFC 4231 vector
    vpmovmskb eax, ymm0                 ; Pack 32 byte-mask MSBs into 32-bit EAX
    vzeroupper                          ; Clear upper 128 bits of YMM0-15
    cmp eax, -1                         ; All 32 bytes matched (0xFFFFFFFF)?
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
