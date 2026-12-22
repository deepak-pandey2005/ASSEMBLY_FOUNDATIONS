; ==============================================================================
; Program: debug_target.asm
; Description: Target binary designed for GDB exploration (stepping, flags, memory)
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Signed Overflow (OF/SF), RFLAGS & GDB Memory Watch:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. 64-bit Add:                                                          │
;   │      RAX(0x1111222233334444)+RBX(0x5555666677778888)=0x66668888AAAACCCC │
;   │      (CF=0, OF=0, SF=0, ZF=0)                                           │
;   │ 2. Signed INT64_MAX Overflow:                                           │
;   │      RCX = 0x7FFFFFFFFFFFFFFF (+9223372036854775807)                    │
;   │      add rcx, 1 ──> RCX = 0x8000000000000000 (INT64_MIN!)               │
;   │      RFLAGS: OF=1 (signed wrap!), SF=1 (MSB=1), CF=0 (no unsigned car)  │
;   │ 3. Signed Branch (cmp rcx, 0; jl .was_negative):                        │
;   │      SF=1, OF=0 -> SF != OF -> TAKEN -> RDI = 20                        │
;   │ 4. BSS Store:                                                           │
;   │      workspace[0]=RAX, workspace[1]=RCX (inspect: `x/4xg &workspace`)   │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; static const uint64_t magic_num = 0xCAFEBABE1337BEEFULL;
; static const char     secret[]    = "SecretPasscode";
;
; static uint64_t workspace[4];
;
; int main(void) {
;     // 1. Register addition
;     uint64_t rax = 0x1111222233334444ULL;
;     uint64_t rbx = 0x5555666677778888ULL;
;     rax += rbx; // 0x66668888AAAA CCCC
;
;     // 2. Signed overflow test
;     int64_t rcx = 0x7FFFFFFFFFFFFFFFULL; // INT64_MAX
;     rcx += 1; // Wraps around to negative INT64_MIN (-9223372036854775808), sets SF & OF!
;
;     // 3. String pointer
;     const char *rsi = secret;
;
;     // 4. Branching
;     int64_t rdi;
;     if (rcx < 0) {
;         rdi = 20;
;     } else {
;         rdi = 10;
;     }
;
;     // 5. Store into BSS array
;     workspace[0] = rax;
;     workspace[1] = (uint64_t)rcx;
;
;     _exit(0);
; }
; ==============================================================================

section .data
    magic_num: dq 0xCAFEBABE1337BEEF
    secret:    db "SecretPasscode", 0

section .bss
    workspace: resq 4

section .text
global _start

_start:
    ; [GDB Tip]: Set breakpoint here: `b *_start`
    nop                         ; 1-byte 0x90 (xchg eax, eax): clean GDB breakpoint landing pad
    mov rax, 0x1111222233334444 ; RAX = 0x1111222233334444 (64-bit imm mov, no RFLAGS change)
    mov rbx, 0x5555666677778888 ; RBX = 0x5555666677778888
    add rax, rbx                ; RAX = 0x66668888AAAACCCC; CF=0, OF=0, SF=0, ZF=0

    ; Test overflow flag:
    mov rcx, 0x7FFFFFFFFFFFFFFF ; RCX = INT64_MAX (sign bit = 0, all other bits = 1)
    add rcx, 1                  ; RCX wraps to INT64_MIN (0x8000..00): sets OF=1 & SF=1!

    ; Examine string memory:
    lea rsi, [secret]           ; RSI = &secret[0] via AGU (no mem read; GDB: `x/s $rsi`)

    ; Test conditional branch:
    cmp rcx, 0                  ; Virtual sub (RCX - 0): sets SF=1, OF=0, ZF=0 (fuses with jl)
    jl  .was_negative           ; Signed < 0 (SF != OF): TAKEN for INT64_MIN
    mov rdi, 10                 ; Skipped path
    jmp .done

.was_negative:
    mov rdi, 20                 ; RDI = 20 (executed because RCX wrapped negative)

.done:
    ; Store into BSS and examine with `x/4xg &workspace`
    mov [workspace], rax        ; L1d store: workspace[0] = 0x66668888AAAACCCC
    mov [workspace + 8], rcx    ; L1d store: workspace[1] = 0x8000000000000000

    ; Exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (dependency-breaking zero idiom)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
