; ==============================================================================
; projects/19_dyn_elf_linker/dyn_link_opt.asm
; Dynamic ELF64 Shared Object (.so) Symbol Resolver & Invoker in Pure Assembly
; Loads libguest.so, maps PT_LOAD, parses PT_DYNAMIC (DT_SYMTAB + DT_STRTAB),
; resolves "guest_magic_add" by name, and calls guest_magic_add(20, 22) == 42!
; ==============================================================================
%include "../../lib/io.inc"
%include "../../lib/elf.inc"

section .data
    so_path:  db "libguest.so", 0
    sym_name: db "guest_magic_add", 0
    msg_ok:   db "[+] [OPT DYN-LD] Resolved 'guest_magic_add' from libguest.so -> 42!", 10
    len_ok:   equ $ - msg_ok

section .bss
    stat_buf: resb 144

section .text
global _start
_start:
    mov eax, SYS_OPEN
    lea rdi, [rel so_path]
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .fail
    mov r12d, eax

    mov eax, SYS_FSTAT
    mov edi, r12d
    lea rsi, [rel stat_buf]
    syscall
    mov r13, [rel stat_buf + 48]        ; st_size

    mov eax, SYS_MMAP
    xor edi, edi
    mov rsi, r13
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov rbx, rax                        ; raw .so file

    mov eax, SYS_READ
    mov edi, r12d
    mov rsi, rbx
    mov rdx, r13
    syscall
    mov eax, SYS_CLOSE
    mov edi, r12d
    syscall

    cmp dword [rbx], ELF_MAGIC
    jne .fail
    mov r14, [rbx + 32]                 ; e_phoff
    movzx r15d, word [rbx + 56]         ; e_phnum

    ; Find max PT_LOAD vaddr end
    xor r8, r8
    lea rcx, [rbx + r14]
    mov edx, r15d
.sz_lp:
    test edx, edx
    jz .alloc
    cmp dword [rcx], PT_LOAD
    jne .nx_sz
    mov rax, [rcx + 16]
    add rax, [rcx + 40]
    cmp rax, r8
    cmovg r8, rax
.nx_sz:
    add rcx, PHDR_SIZE
    dec edx
    jmp .sz_lp

.alloc:
    add r8, 4095
    and r8, ~4095
    mov eax, SYS_MMAP
    xor edi, edi
    mov rsi, r8
    mov edx, 7                          ; PROT_RWX
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov rbp, rax                        ; load_base

    ; Map PT_LOAD segments & locate PT_DYNAMIC
    lea rcx, [rbx + r14]
    mov edx, r15d
    xor r9, r9                          ; dyn_vaddr
.mp_lp:
    test edx, edx
    jz .parse_dyn
    cmp dword [rcx], PT_DYNAMIC
    jne .chk_ld
    mov r9, [rcx + 16]
    jmp .nx_mp
.chk_ld:
    cmp dword [rcx], PT_LOAD
    jne .nx_mp
    mov rsi, rbx
    add rsi, [rcx + 8]
    mov rdi, rbp
    add rdi, [rcx + 16]
    push rcx
    mov rcx, [rcx + 32]
    rep movsb
    pop rcx
.nx_mp:
    add rcx, PHDR_SIZE
    dec edx
    jmp .mp_lp

.parse_dyn:
    test r9, r9
    jz .fail
    lea rsi, [rbp + r9]
    xor r10, r10                        ; DT_STRTAB
    xor r11, r11                        ; DT_SYMTAB
.d_lp:
    mov rax, [rsi]
    test rax, rax
    jz .find_sym
    cmp rax, DT_STRTAB
    jne .c_sym
    mov r10, [rsi + 8]
    jmp .nx_d
.c_sym:
    cmp rax, DT_SYMTAB
    jne .nx_d
    mov r11, [rsi + 8]
.nx_d:
    add rsi, 16
    jmp .d_lp

.find_sym:
    ; Note: on x86-64 shared objects, DT_STRTAB/DT_SYMTAB may be offsets or relocated;
    ; if < rbp, add rbp!
    cmp r10, rbp
    jae .s1_ok
    add r10, rbp
.s1_ok:
    cmp r11, rbp
    jae .s2_ok
    add r11, rbp
.s2_ok:
    ; Scan Elf64_Sym entries (24B each) until st_value != 0 and name matches "guest_magic_add"
    mov rcx, 1
.sym_lp:
    cmp rcx, 64
    jge .fail
    imul rax, rcx, SYM_SIZE
    mov edi, [r11 + rax]                ; st_name
    lea rsi, [r10 + rdi]                ; symbol name string
    lea r8, [rel sym_name]
    xor edx, edx
.cmp_n:
    mov r9b, [rsi + rdx]
    cmp r9b, [r8 + rdx]
    jne .nx_sym
    test r9b, r9b
    jz .got_sym
    inc edx
    jmp .cmp_n
.nx_sym:
    inc rcx
    jmp .sym_lp

.got_sym:
    imul rax, rcx, SYM_SIZE
    mov rax, [r11 + rax + 8]            ; st_value
    add rax, rbp                        ; load_base + st_value
    mov edi, 20
    mov esi, 22
    call rax
    cmp eax, 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0

.fail:
    EXIT_CODE 1
