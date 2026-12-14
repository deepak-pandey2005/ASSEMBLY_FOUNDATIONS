; ==============================================================================
; tutorials/27_minimal_elf_golfing/tiny_write_golf.asm
; Size-Golfed (<160B) Handcrafted ELF64 Executable: prints "OK\n" & exits 42!
; Assemble: nasm -f bin tiny_write_golf.asm -o tiny_write_golf && chmod +x tiny_write_golf
; ==============================================================================
BITS 64
ORG 0x400000

ehdr:
    db 0x7F, "ELF", 2, 1, 1, 0
    times 8 db 0
    dw 2                                ; ET_EXEC
    dw 62                               ; EM_X86_64
    dd 1
    dq _start                           ; e_entry
    dq phdr - $$                        ; e_phoff
    dq 0
    dd 0
    dw 64
    dw 56
    dw 1
    dw 0, 0, 0

phdr:
    dd 1                                ; PT_LOAD
    dd 5                                ; PF_R | PF_X
    dq 0
    dq $$
    dq $$
    dq file_end - $$
    dq file_end - $$
    dq 0x1000

_start:
    mov al, 1                           ; sys_write
    mov dil, 1                          ; stdout
    lea rsi, [rel msg]
    mov dl, 3
    syscall
    mov al, 60                          ; sys_exit
    mov dil, 42
    syscall

msg: db "OK", 10
file_end:
