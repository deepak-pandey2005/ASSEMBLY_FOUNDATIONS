; ==============================================================================
; projects/21_x86_encoder_disasm/x86_codec_opt.asm
; x86-64 Instruction Encoder & ModR/M Field Decoder:
;   - Encodes `add rax, rdi` (REX.W=0x48, Opcode=0x01, ModR/M=0xF8) + `ret` (0xC3)
;   - Executes encoded function: fn(rdi=22) with rax-init=20 -> 42!
;   - Decodes ModR/M (mod=3, reg=7=RDI, rm=0=RAX) and prints verification!
; ==============================================================================
; Byte-by-Byte x86-64 Encoding:
;   [48] REX.W=1 (64-bit) | [01] ADD r/m64, r64 | [F8] ModR/M (11_111_000b) | [C3] RET
; ==============================================================================
%include "../../lib/io.inc"

section .data
    msg_ok: db "[+] [OPT x86-64 CODEC] Encoded, executed & decoded ModR/M (48 01 F8 C3) -> 42!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 4096
    mov edx, 7                          ; PROT_RWX
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov r12, rax

    ; Encode: mov eax, 20 (B8 14 00 00 00) | add rax, rdi (48 01 F8) | ret (C3)
    mov byte  [r12 + 0], 0xB8
    mov dword [r12 + 1], 20
    mov byte  [r12 + 5], 0x48           ; REX.W
    mov byte  [r12 + 6], 0x01           ; ADD r/m64, r64
    ; Build ModR/M byte programmatically: (mod=3 << 6) | (reg=7 << 3) | (rm=0) = 0xF8
    mov eax, (3 << 6) | (7 << 3) | 0
    mov [r12 + 7], al
    mov byte  [r12 + 8], 0xC3           ; RET

    ; Decode ModR/M at [r12 + 7] and verify mod==3, reg==7, rm==0
    movzx ecx, byte [r12 + 7]
    mov edx, ecx
    shr edx, 6                          ; mod
    cmp edx, 3
    jne .fail
    mov edx, ecx
    shr edx, 3
    and edx, 7                          ; reg (RDI)
    cmp edx, 7
    jne .fail
    and ecx, 7                          ; rm (RAX)
    test ecx, ecx
    jnz .fail

    ; Execute encoded machine code with rdi = 22 -> returns 20 + 22 = 42!
    mov edi, 22
    call r12
    cmp eax, 42
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
