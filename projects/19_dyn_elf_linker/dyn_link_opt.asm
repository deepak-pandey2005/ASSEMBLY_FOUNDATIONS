; ==============================================================================
; projects/19_dyn_elf_linker/dyn_link_opt.asm
; Dynamic ELF64 Shared Object (.so) Symbol Resolver & Invoker in Pure Assembly
; Loads libguest.so, maps PT_LOAD, parses PT_DYNAMIC (DT_SYMTAB + DT_STRTAB),
; resolves "guest_magic_add" by name, and calls guest_magic_add(20, 22) == 42!
;
; CPU Execution & Ring-3 <-> Ring-0 Syscall / ELF64 Memory Mapping Flow:
;   +-----------------------------------------------------------------------+
;   | Ring 3 (User Mode)                   Ring 0 (Linux Kernel)            |
;   | 1. syscall SYS_OPEN("libguest.so") -> returns fd in RAX -> R12D       |
;   | 2. syscall SYS_FSTAT(fd, stat_buf) -> reads st_size ([+48]) -> R13    |
;   | 3. syscall SYS_MMAP(RW, ANON)      -> raw file buffer ptr -> RBX      |
;   | 4. syscall SYS_READ + SYS_CLOSE    -> copies .so bytes into [RBX]     |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | ELF64 Header & Program Header Scan (in-memory @ RBX):                 |
;   |   [RBX+0] == 0x7F,"ELF" | R14 = e_phoff ([RBX+32]) | R15 = e_phnum    |
;   |   Loop .sz_lp: max(p_vaddr + p_memsz) across PT_LOAD -> page-align R8 |
;   |   syscall SYS_MMAP(RWX=7, ANON) -> load_base -> RBP                   |
;   |   Loop .mp_lp: rep movsb copies PT_LOAD file_sz -> [RBP + p_vaddr]    |
;   |                records PT_DYNAMIC p_vaddr -> R9                       |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | Dynamic Symbol Resolution & Indirect Call:                            |
;   |   Walk Elf64_Dyn @ [RBP+R9]: DT_STRTAB -> R10, DT_SYMTAB -> R11       |
;   |   Walk Elf64_Sym (24B each): compare strtab[st_name] == "guest_..."   |
;   |   Target RIP = RBP + st_value ([R11 + rcx*24 + 8])                    |
;   |   EDI=20, ESI=22 -> call RAX -> libguest.so: lea eax,[rdi+rsi] -> 42  |
;   +-----------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"
%include "../../lib/elf.inc"

section .data
    so_path:  db "libguest.so", 0
    sym_name: db "guest_magic_add", 0
    msg_ok:   db "[+] [OPT DYN-LD] Resolved 'guest_magic_add' from libguest.so -> 42!", 10
    len_ok:   equ $ - msg_ok

section .bss
    stat_buf: resb 144                  ; Linux x86-64 struct stat (144 bytes; st_size at +48)

section .text
global _start
_start:
    mov eax, SYS_OPEN                   ; RAX = 2 (sys_open); 32-bit write zero-extends RAX[63:32]=0
    lea rdi, [rel so_path]              ; RDI = RIP-relative ptr to "libguest.so" (arg0: pathname)
    xor esi, esi                        ; RSI = 0 (O_RDONLY, arg1: flags); zero-extends + clears RFLAGS
    xor edx, edx                        ; RDX = 0 (arg2: mode, unused for O_RDONLY)
    syscall                             ; Ring-3 -> Ring-0 transition; RCX=RIP, R11=RFLAGS; RAX=fd
    test eax, eax                       ; Sets SF=RAX[31], ZF=(EAX==0); checks for negative errno
    js .fail                            ; Jump if Sign Flag (SF=1, fd < 0)
    mov r12d, eax                       ; Save file descriptor in R12D (zero-extends R12[63:32]=0)

    mov eax, SYS_FSTAT                  ; RAX = 5 (sys_fstat)
    mov edi, r12d                       ; RDI = fd (arg0)
    lea rsi, [rel stat_buf]             ; RSI = &stat_buf (arg1)
    syscall                             ; Kernel populates 144-byte struct stat in .bss
    mov r13, [rel stat_buf + 48]        ; R13 = st_size (64-bit file size at offset 48)

    mov eax, SYS_MMAP                   ; RAX = 9 (sys_mmap)
    xor edi, edi                        ; RDI = NULL (kernel chooses virtual address)
    mov rsi, r13                        ; RSI = length (st_size)
    mov edx, 3                          ; RDX = PROT_READ | PROT_WRITE (0x1 | 0x2)
    mov r10d, 0x22                      ; R10 = MAP_PRIVATE | MAP_ANONYMOUS (0x02 | 0x20)
    mov r8, -1                          ; R8 = -1 (fd ignored for MAP_ANONYMOUS)
    xor r9d, r9d                        ; R9 = 0 (offset)
    syscall                             ; Ring-0 allocates anonymous RW pages; RAX = VA or -errno
    cmp rax, -4095                      ; Kernel error check: values in [-4095, -1] are -errno
    jae .fail                           ; Unsigned >= (CF=0) detects negative kernel error codes
    mov rbx, rax                        ; RBX = base pointer of raw .so file buffer

    mov eax, SYS_READ                   ; RAX = 0 (sys_read)
    mov edi, r12d                       ; RDI = fd
    mov rsi, rbx                        ; RSI = raw buffer
    mov rdx, r13                        ; RDX = st_size bytes to read
    syscall                             ; Read entire libguest.so into memory
    mov eax, SYS_CLOSE                  ; RAX = 3 (sys_close)
    mov edi, r12d                       ; RDI = fd
    syscall                             ; Close file descriptor

    cmp dword [rbx], ELF_MAGIC          ; Verify 4-byte ELF magic 0x464C457F ("\x7FELF")
    jne .fail                           ; Abort if ZF=0 (not an ELF binary)
    mov r14, [rbx + 32]                 ; R14 = Elf64_Ehdr.e_phoff (program header table offset)
    movzx r15d, word [rbx + 56]         ; R15D = zero-extended Elf64_Ehdr.e_phnum (header count)

    ; Find max PT_LOAD vaddr end
    xor r8, r8                          ; R8 = 0 (tracks highest virtual address end: p_vaddr + p_memsz)
    lea rcx, [rbx + r14]                ; RCX = &Elf64_Phdr[0] in raw buffer
    mov edx, r15d                       ; EDX = loop counter (e_phnum)
.sz_lp:
    test edx, edx                       ; ZF=1 when all program headers scanned
    jz .alloc                           ; Exit loop if EDX == 0
    cmp dword [rcx], PT_LOAD            ; Check Elf64_Phdr.p_type == PT_LOAD (1)
    jne .nx_sz                          ; Skip non-loadable segments
    mov rax, [rcx + 16]                 ; RAX = p_vaddr (offset 16 in Elf64_Phdr)
    add rax, [rcx + 40]                 ; RAX = p_vaddr + p_memsz (offset 40)
    cmp rax, r8                         ; Compare segment end against current max in R8
    cmovg r8, rax                       ; Branchless conditional move: R8 = max(R8, RAX) if signed >
.nx_sz:
    add rcx, PHDR_SIZE                  ; Advance RCX to next 56-byte Elf64_Phdr
    dec edx                             ; EDX-- (updates ZF/SF/OF, preserves CF)
    jmp .sz_lp

.alloc:
    add r8, 4095                        ; Round up total virtual span to next 4 KiB page boundary
    and r8, ~4095                       ; Clear low 12 bits (page-aligned allocation size)
    mov eax, SYS_MMAP                   ; RAX = 9 (sys_mmap)
    xor edi, edi                        ; RDI = NULL (let kernel pick ASLR base)
    mov rsi, r8                         ; RSI = page-aligned image size
    mov edx, 7                          ; PROT_RWX (PROT_READ=1 | PROT_WRITE=2 | PROT_EXEC=4)
    mov r10d, 0x22                      ; R10 = MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                          ; R8 = -1 (no backing fd)
    xor r9d, r9d                        ; R9 = 0 (offset)
    syscall                             ; Allocate executable memory image for shared object
    cmp rax, -4095                      ; Check for mmap failure (-4095..-1)
    jae .fail
    mov rbp, rax                        ; load_base (RBP holds runtime base address of .so)

    ; Map PT_LOAD segments & locate PT_DYNAMIC
    lea rcx, [rbx + r14]                ; Reset RCX to &Elf64_Phdr[0]
    mov edx, r15d                       ; Reset EDX = e_phnum
    xor r9, r9                          ; dyn_vaddr = 0 (will hold PT_DYNAMIC p_vaddr)
.mp_lp:
    test edx, edx
    jz .parse_dyn                       ; Done mapping all segments
    cmp dword [rcx], PT_DYNAMIC         ; Is p_type == PT_DYNAMIC (2)?
    jne .chk_ld
    mov r9, [rcx + 16]                  ; Save PT_DYNAMIC p_vaddr in R9
    jmp .nx_mp
.chk_ld:
    cmp dword [rcx], PT_LOAD            ; Is p_type == PT_LOAD (1)?
    jne .nx_mp
    mov rsi, rbx                        ; RSI = raw .so base
    add rsi, [rcx + 8]                  ; RSI += p_offset (source bytes in file buffer)
    mov rdi, rbp                        ; RDI = load_base
    add rdi, [rcx + 16]                 ; RDI += p_vaddr (destination in RWX image)
    push rcx                            ; Save phdr pointer across rep movsb
    mov rcx, [rcx + 32]                 ; RCX = p_filesz (byte count to copy)
    rep movsb                           ; Hardware string copy: memcpy(RDI, RSI, RCX)
    pop rcx                             ; Restore phdr pointer
.nx_mp:
    add rcx, PHDR_SIZE                  ; Advance to next 56-byte program header
    dec edx
    jmp .mp_lp

.parse_dyn:
    test r9, r9                         ; Ensure PT_DYNAMIC was found
    jz .fail
    lea rsi, [rbp + r9]                 ; RSI = runtime address of Elf64_Dyn[] table
    xor r10, r10                        ; DT_STRTAB pointer/offset accumulator
    xor r11, r11                        ; DT_SYMTAB pointer/offset accumulator
.d_lp:
    mov rax, [rsi]                      ; RAX = Elf64_Dyn.d_tag (8 bytes)
    test rax, rax                       ; d_tag == DT_NULL (0) marks end of dynamic array
    jz .find_sym
    cmp rax, DT_STRTAB                  ; d_tag == DT_STRTAB (5)?
    jne .c_sym
    mov r10, [rsi + 8]                  ; R10 = d_un.d_ptr for .dynstr
    jmp .nx_d
.c_sym:
    cmp rax, DT_SYMTAB                  ; d_tag == DT_SYMTAB (6)?
    jne .nx_d
    mov r11, [rsi + 8]                  ; R11 = d_un.d_ptr for .dynsym
.nx_d:
    add rsi, 16                         ; Advance to next 16-byte Elf64_Dyn entry
    jmp .d_lp

.find_sym:
    ; Note: on x86-64 shared objects, DT_STRTAB/DT_SYMTAB may be offsets or relocated;
    ; if < rbp, add rbp!
    cmp r10, rbp                        ; Compare unrelocated/relocated address against load_base
    jae .s1_ok                          ; Already >= RBP means already relocated
    add r10, rbp                        ; Relocate: R10 = load_base + DT_STRTAB offset
.s1_ok:
    cmp r11, rbp
    jae .s2_ok
    add r11, rbp                        ; Relocate: R11 = load_base + DT_SYMTAB offset
.s2_ok:
    ; Scan Elf64_Sym entries (24B each) until st_value != 0 and name matches "guest_magic_add"
    mov rcx, 1                          ; Start at symbol index 1 (index 0 is STN_UNDEF)
.sym_lp:
    cmp rcx, 64                         ; Bounded scan of up to 64 dynamic symbols
    jge .fail
    imul rax, rcx, SYM_SIZE             ; RAX = symbol_index * 24 (Elf64_Sym size)
    mov edi, [r11 + rax]                ; st_name (32-bit offset into .dynstr)
    lea rsi, [r10 + rdi]                ; symbol name string pointer in .dynstr
    lea r8, [rel sym_name]              ; R8 = &"guest_magic_add"
    xor edx, edx                        ; EDX = character index i = 0
.cmp_n:
    mov r9b, [rsi + rdx]                ; R9B = candidate_name[i] (1-byte load)
    cmp r9b, [r8 + rdx]                 ; Compare against target sym_name[i]; sets ZF
    jne .nx_sym                         ; Mismatch -> advance to next Elf64_Sym
    test r9b, r9b                       ; Both bytes equal and == '\0'?
    jz .got_sym                         ; Full null-terminated string match!
    inc edx                             ; i++
    jmp .cmp_n
.nx_sym:
    inc rcx                             ; symbol_index++
    jmp .sym_lp

.got_sym:
    imul rax, rcx, SYM_SIZE             ; RAX = matched_index * 24
    mov rax, [r11 + rax + 8]            ; st_value (offset 8 in Elf64_Sym: relative vaddr)
    add rax, rbp                        ; load_base + st_value = resolved function address
    mov edi, 20                         ; Arg0 (System V AMD64 ABI): EDI = 20
    mov esi, 22                         ; Arg1 (System V AMD64 ABI): ESI = 22
    call rax                            ; Indirect call into mapped libguest.so RWX page
    cmp eax, 42                         ; Verify return value (20 + 22 == 42)
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)

.fail:
    EXIT_CODE 1                         ; sys_exit(1)
