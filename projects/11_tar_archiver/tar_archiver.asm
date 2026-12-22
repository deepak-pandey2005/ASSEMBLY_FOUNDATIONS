; ==============================================================================
; Standalone Project 11: Pure x86-64 Assembly POSIX tar Archiver & Extractor
; Architecture: x86-64 (Linux ELF)
; Description:  A standalone POSIX ustar-compliant archive tool CLI.
;               Creates, lists, and extracts standard uncompressed .tar archives.
;               Fully interoperable with the Linux GNU tar utility.
; Zero external libraries or C runtime dependencies. Pure Linux system calls.
;
; CPU EXECUTION & DATAFLOW DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. CLI STACK PARSING & COMMAND DISPATCH                                  |
; |    pop rax (argc) -> pop rsi (argv[0..2]) -> str_eq(argv[1], cmd_*)      |
; +--------------------------------------------------------------------------+
;                                      |
;          +---------------------------+---------------------------+
;          v                           v                           v
; +-------------------+     +---------------------+     +--------------------+
; | .do_create        |     | .do_list            |     | .do_extract        |
; | SYS_OPEN(tar,577) |     | SYS_OPEN(tar, 0)    |     | SYS_OPEN(tar, 0)   |
; | For each file:    |     | Loop 512B headers:  |     | Loop 512B headers: |
; |  SYS_FSTAT -> r14 |     |  parse_octal(size)  |     |  parse_octal(size) |
; |  rep stosb 512B   |     |  print name & size  |     |  SYS_OPEN(out,577) |
; |  format_octal x5  |     |  SYS_LSEEK(SEEK_CUR)|     |  4KB SYS_READ/WRITE|
; |  scalar byte sum  |     |   skip aligned blks |     |  SYS_LSEEK padding |
; |  4KB copy + pad   |     +---------------------+     +--------------------+
; |  1024B EOF zeros  |
; +-------------------+

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/stat.h>
; #include <fcntl.h>
; #include <unistd.h>
; #include <string.h>
; #include <stdint.h>
;
; // 512-byte POSIX ustar archive header
; struct posix_header {
;     char name[100];     // File name
;     char mode[8];       // Permissions (octal)
;     char uid[8];        // User ID (octal)
;     char gid[8];        // Group ID (octal)
;     char size[12];      // File size in bytes (octal)
;     char mtime[12];     // Modification time (octal)
;     char chksum[8];     // Header checksum (octal)
;     char typeflag;      // '0' = regular file
;     char linkname[100];
;     char magic[6];      // "ustar\0"
;     char version[2];    // "00"
;     char uname[32]; char gname[32];
;     char devmajor[8]; char devminor[8]; char prefix[155];
; };
;
; int main(int argc, char **argv) {
;     // Handles CLI commands:
;     // 1. "create" <archive.tar> <files...>: Read stats, write headers, copy data padded to 512B
;     // 2. "list"   <archive.tar>: Scan 512B blocks, print file names and sizes
;     // 3. "extract"<archive.tar>: Read header, open target file, write payload bytes
;     _exit(0);
; }
; ==============================================================================

global _start

; --- Linux System Call Numbers (x86-64) ---
%define SYS_READ            0
%define SYS_WRITE           1
%define SYS_OPEN            2
%define SYS_CLOSE           3
%define SYS_FSTAT           5
%define SYS_LSEEK           8
%define SYS_EXIT            60

; --- File Open Flags & Constants ---
%define O_RDONLY            0
%define O_WRONLY            1
%define O_CREAT             64
%define O_TRUNC             512
%define O_CREAT_WRTRUNC     (O_WRONLY | O_CREAT | O_TRUNC)  ; 577

%define SEEK_CUR            1

%define STDIN_FILENO        0
%define STDOUT_FILENO       1
%define STDERR_FILENO       2

%define TAR_BLOCK_SIZE      512
%define STAT_SIZE           144

; struct stat offsets
%define STAT_MODE_OFF       24
%define STAT_SIZE_OFF       48
%define STAT_MTIME_OFF      88

section .data
    banner:
        db 0x1B, "[1;36m", "==========================================================", 0x1B, "[0m", 10
        db 0x1B, "[1;32m", " [PROJECT 11] Pure x86-64 Assembly POSIX tar Archiver", 0x1B, "[0m", 10
        db 0x1B, "[1;36m", "==========================================================", 0x1B, "[0m", 10
    banner_len equ $ - banner

    usage_msg:
        db "Usage: asm_tar <command> <archive.tar> [files...]", 10, 10
        db "Commands:", 10
        db "  create  <archive.tar> <file1> [file2...] - Create a POSIX ustar archive", 10
        db "  list    <archive.tar>                    - List files inside archive", 10
        db "  extract <archive.tar>                    - Extract files from archive", 10
    usage_msg_len equ $ - usage_msg

    cmd_create:     db "create", 0
    cmd_list:       db "list", 0
    cmd_extract:    db "extract", 0

    magic_ustar:    db "ustar", 0       ; 6 bytes
    version_ustar:  db "00"             ; 2 bytes
    user_str:       db "user", 0        ; 5 bytes

    msg_creating:
        db "[-] Creating POSIX tar archive: ", 0x1B, "[1;37m", 0
    msg_adding:
        db "  [+] Adding file: ", 0x1B, "[32m", 0
    msg_bytes:
        db 0x1B, "[0m", " (", 0
    msg_bytes_close:
        db " bytes)", 10, 0
    msg_create_success:
        db 0x1B, "[1;32m", "[+] Archive created successfully with 1024-byte EOF padding!", 0x1B, "[0m", 10
    msg_create_success_len equ $ - msg_create_success

    msg_listing:
        db "[-] Listing contents of archive: ", 0x1B, "[1;37m", 0
    msg_extracting:
        db "[-] Extracting contents from archive: ", 0x1B, "[1;37m", 0
    msg_extracted_file:
        db "  [+] Extracted: ", 0x1B, "[32m", 0

    msg_err_open:
        db 0x1B, "[31m", "[-] Error: Failed to open file or archive.", 0x1B, "[0m", 10
    msg_err_open_len equ $ - msg_err_open

    msg_err_stat:
        db 0x1B, "[31m", "[-] Error: Failed to retrieve file metadata via sys_fstat.", 0x1B, "[0m", 10
    msg_err_stat_len equ $ - msg_err_stat

    newline:
        db 10

section .bss
    argc:           resq 1
    argv_cmd:       resq 1
    argv_tar:       resq 1
    file_indices:   resq 16     ; up to 16 input files
    file_count:     resq 1

    tar_fd:         resq 1
    in_fd:          resq 1
    out_fd:         resq 1

    align 8
    stat_buf:       resb STAT_SIZE
    align 8
    header_block:   resb TAR_BLOCK_SIZE
    io_buf:         resb 4096
    num_buf:        resb 32

section .text

_start:
    ; Read argc and argv from Linux ELF initial process stack
    pop rax                 ; rax = argc (RSP += 8)
    mov [argc], rax         ; store argc in .bss

    cmp rax, 3              ; RFLAGS updated for argc - 3
    jl .show_usage          ; require at least: prog <cmd> <archive.tar>

    ; Print Banner
    mov rsi, banner         ; Arg2 (RSI) = RIP-absolute address of ANSI banner string
    mov rdx, banner_len     ; Arg3 (RDX) = banner byte length
    call print_str          ; Push return RIP and invoke sys_write(STDOUT, banner, banner_len)

    pop rsi                 ; argv[0] (binary name)
    pop rsi                 ; argv[1] (command: create / list / extract)
    mov [argv_cmd], rsi     ; Store argv[1] pointer into .bss [argv_cmd]

    pop rsi                 ; argv[2] (archive.tar)
    mov [argv_tar], rsi     ; Store argv[2] pointer into .bss [argv_tar]

    ; Check if command == "create"
    mov rdi, [argv_cmd]     ; Arg1 (RDI) = argv[1] pointer
    mov rsi, cmd_create     ; Arg2 (RSI) = address of "create\0"
    call str_eq             ; returns rax = 1 if equal, 0 otherwise
    test rax, rax           ; sets ZF=1 if rax == 0
    jnz .do_create          ; Jump to archive creation if ZF=0 (matched "create")

    ; Check if command == "list"
    mov rdi, [argv_cmd]     ; Arg1 (RDI) = argv[1] pointer
    mov rsi, cmd_list       ; Arg2 (RSI) = address of "list\0"
    call str_eq             ; Compare strings; returns 1 or 0 in RAX
    test rax, rax           ; Sets ZF=1 if RAX == 0
    jnz .do_list            ; Jump to archive listing if ZF=0 (matched "list")

    ; Check if command == "extract"
    mov rdi, [argv_cmd]     ; Arg1 (RDI) = argv[1] pointer
    mov rsi, cmd_extract    ; Arg2 (RSI) = address of "extract\0"
    call str_eq             ; Compare strings; returns 1 or 0 in RAX
    test rax, rax           ; Sets ZF=1 if RAX == 0
    jnz .do_extract         ; Jump to archive extraction if ZF=0 (matched "extract")

.show_usage:
    mov rsi, banner         ; Arg2 (RSI) = banner string pointer
    mov rdx, banner_len     ; Arg3 (RDX) = banner length
    call print_str          ; Write banner to stdout

    mov rsi, usage_msg      ; Arg2 (RSI) = CLI usage help text
    mov rdx, usage_msg_len  ; Arg3 (RDX) = usage_msg byte count
    call print_str          ; Write usage message to stdout

    mov rax, SYS_EXIT       ; RAX = 60 (__NR_exit)
    mov rdi, 1              ; Arg1 (RDI) = exit code 1 (invalid CLI invocation)
    syscall                 ; Ring-3 -> Ring-0 trap; terminates process

; ------------------------------------------------------------------------------
; COMMAND: CREATE ARCHIVE
; ------------------------------------------------------------------------------
.do_create:
    ; argc must be at least 4 (asm_tar create archive.tar file1 ...)
    mov rax, [argc]         ; Load saved argc from .bss
    cmp rax, 4              ; Compare argc vs 4 (updates RFLAGS: SF, OF, ZF, CF)
    jl .show_usage          ; Branch if SF != OF (fewer than 1 input file specified)

    ; Remaining argv elements on stack are input files
    sub rax, 3              ; rax = number of input files
    mov [file_count], rax   ; Store input file count in .bss

    xor rcx, rcx            ; RCX = 0 (input file argv index)
.read_args:
    pop rsi                 ; Pop next input filename pointer from stack (RSP += 8)
    mov [file_indices + rcx*8], rsi ; Store pointer at file_indices[rcx] (8-byte scaled index)
    inc rcx                 ; RCX += 1; updates RFLAGS (ZF, SF, OF)
    cmp rcx, [file_count]   ; Compare index RCX against total file_count
    jl .read_args           ; Loop while RCX < file_count

    ; Print creating message
    mov rsi, msg_creating   ; RSI = "[-] Creating POSIX tar archive: ..."
    call print_cstr         ; Print NUL-terminated prefix
    mov rsi, [argv_tar]     ; RSI = archive path string pointer
    call print_cstr         ; Print archive path
    mov rsi, newline        ; RSI = "\n"
    mov rdx, 1              ; RDX = 1 byte
    call print_str          ; Write trailing newline

    ; Open archive for writing: sys_open(archive, O_CREAT_WRTRUNC, 0644)
    mov rax, SYS_OPEN       ; RAX = 2 (__NR_open)
    mov rdi, [argv_tar]     ; Arg1 (RDI) = archive filename pointer
    mov rsi, O_CREAT_WRTRUNC ; Arg2 (RSI) = O_WRONLY|O_CREAT|O_TRUNC (577)
    mov rdx, 420             ; 0644 octal = 420 decimal
    syscall                 ; Ring-3 -> Ring-0 sys_open; returns tar_fd or -errno in RAX

    cmp rax, 0              ; Check open result (updates SF, ZF, OF)
    jl .err_open_archive    ; Branch if RAX < 0 (failed to create/open archive)
    mov [tar_fd], rax       ; Save output archive fd in .bss [tar_fd]

    ; Loop over each file to add to archive
    xor r12, r12            ; r12 = file index (0..file_count-1)
.file_loop:
    mov r13, [file_indices + r12*8] ; r13 = filename pointer

    ; Open input file: sys_open(filename, O_RDONLY)
    mov rax, SYS_OPEN       ; RAX = 2 (__NR_open)
    mov rdi, r13            ; Arg1 (RDI) = current input filename pointer
    mov rsi, O_RDONLY       ; Arg2 (RSI) = 0 (read-only)
    xor rdx, rdx            ; Arg3 (RDX) = 0 (mode unused)
    syscall                 ; Ring-3 -> Ring-0 sys_open; returns in_fd in RAX

    cmp rax, 0              ; Check fd >= 0
    jl .err_open_file       ; Branch if RAX < 0
    mov [in_fd], rax        ; Store input file fd in .bss [in_fd]

    ; Query file stats: sys_fstat(in_fd, stat_buf)
    mov rax, SYS_FSTAT      ; RAX = 5 (__NR_fstat)
    mov rdi, [in_fd]        ; Arg1 (RDI) = open input fd
    mov rsi, stat_buf       ; Arg2 (RSI) = 144-byte struct stat buffer
    syscall                 ; Ring-3 -> Ring-0 sys_fstat; populates stat_buf in memory

    cmp rax, 0              ; Check fstat return status
    jl .err_stat            ; Branch if RAX < 0

    ; Extract size, mode, and mtime
    mov r14, [stat_buf + STAT_SIZE_OFF]     ; r14 = file size
    mov r15d, [stat_buf + STAT_MODE_OFF]    ; r15d = mode
    and r15d, 0x1FF                         ; mask permissions (e.g. 0644)

    ; Print adding file line
    mov rsi, msg_adding     ; RSI = "  [+] Adding file: "
    call print_cstr         ; Write prefix
    mov rsi, r13            ; RSI = input filename
    call print_cstr         ; Write filename
    mov rsi, msg_bytes      ; RSI = " ("
    call print_cstr         ; Write separator
    mov rdi, r14            ; Arg1 (RDI) = file size in bytes
    call print_u64          ; Format and print uint64 file size
    mov rsi, msg_bytes_close ; RSI = " bytes)\n"
    call print_cstr         ; Write suffix

    ; --- Build 512-byte ustar Header Block ---
    mov rdi, header_block   ; RDI = destination 512B header block
    mov rcx, TAR_BLOCK_SIZE ; RCX = 512 bytes
    xor al, al              ; AL = 0x00 fill byte
    rep stosb               ; Zero header_block[0..511] (DF=0: RDI++, RCX--)

    ; 1. Copy filename into header_block[0..99]
    mov rdi, header_block   ; Arg1 (RDI) = header_block.name[100]
    mov rsi, r13            ; Arg2 (RSI) = source filename pointer
    call copy_cstr_limit_100 ; Copy up to 99 bytes + NUL

    ; 2. Mode: 8 bytes at offset 100 (octal, e.g. "0000644\0")
    mov edi, r15d           ; Arg1 (RDI) = masked st_mode (32-bit move zero-extends RDI)
    lea rsi, [header_block + 100] ; Arg2 (RSI) = header_block.mode[8]
    mov rdx, 8              ; Arg3 (RDX) = 8-byte field width (7 digits + NUL)
    call format_octal       ; Format mode in ASCII octal

    ; 3. UID: 8 bytes at offset 108 (octal 0001000)
    mov rdi, 1000           ; Arg1 (RDI) = synthetic UID 1000
    lea rsi, [header_block + 108] ; Arg2 (RSI) = header_block.uid[8]
    mov rdx, 8              ; Arg3 (RDX) = 8-byte field width
    call format_octal       ; Format UID in octal

    ; 4. GID: 8 bytes at offset 116 (octal 0001000)
    mov rdi, 1000           ; Arg1 (RDI) = synthetic GID 1000
    lea rsi, [header_block + 116] ; Arg2 (RSI) = header_block.gid[8]
    mov rdx, 8              ; Arg3 (RDX) = 8-byte field width
    call format_octal       ; Format GID in octal

    ; 5. Size: 12 bytes at offset 124 (octal, e.g. "00000000042\0")
    mov rdi, r14            ; Arg1 (RDI) = st_size (uint64)
    lea rsi, [header_block + 124] ; Arg2 (RSI) = header_block.size[12]
    mov rdx, 12             ; Arg3 (RDX) = 12-byte field width (11 digits + NUL)
    call format_octal       ; Format file size in octal

    ; 6. Mtime: 12 bytes at offset 136
    mov rdi, [stat_buf + STAT_MTIME_OFF] ; Arg1 (RDI) = st_mtime from struct stat (+88)
    lea rsi, [header_block + 136] ; Arg2 (RSI) = header_block.mtime[12]
    mov rdx, 12             ; Arg3 (RDX) = 12-byte field width
    call format_octal       ; Format modification timestamp in octal

    ; 7. Checksum placeholder: 8 ASCII spaces at offset 148
    lea rdi, [header_block + 148] ; RDI = header_block.chksum[8]
    mov al, ' '             ; AL = 0x20 (POSIX requires 8 spaces during checksum sum)
    mov rcx, 8              ; RCX = 8 bytes
    rep stosb               ; Fill chksum[0..7] with ' '

    ; 8. Typeflag: '0' (regular file) at offset 156
    mov byte [header_block + 156], '0' ; Store ASCII '0' (AREGTYPE regular file)

    ; 9. Magic: "ustar\0" at offset 257 (6 bytes)
    lea rdi, [header_block + 257] ; RDI = header_block.magic[6]
    mov rsi, magic_ustar    ; RSI = "ustar\0"
    mov rcx, 6              ; RCX = 6 bytes
    rep movsb               ; Copy [RSI++] -> [RDI++] x 6

    ; 10. Version: "00" at offset 263 (2 bytes)
    lea rdi, [header_block + 263] ; RDI = header_block.version[2]
    mov rsi, version_ustar  ; RSI = "00"
    mov rcx, 2              ; RCX = 2 bytes
    rep movsb               ; Copy "00" into ustar version field

    ; 11. Uname & Gname: "user\0" at 265 and 297
    lea rdi, [header_block + 265] ; RDI = header_block.uname[32]
    mov rsi, user_str       ; RSI = "user\0"
    mov rcx, 5              ; RCX = 5 bytes
    rep movsb               ; Copy owner user name

    lea rdi, [header_block + 297] ; RDI = header_block.gname[32]
    mov rsi, user_str       ; RSI = "user\0"
    mov rcx, 5              ; RCX = 5 bytes
    rep movsb               ; Copy owner group name

    ; --- Calculate Header Checksum ---
    ; Sum of all 512 bytes treating each byte as unsigned char
    xor rax, rax                ; rax = running 64-bit unsigned byte sum
    xor rcx, rcx                ; rcx = byte index (0..511)
.chk_sum_loop:
    movzx rdx, byte [header_block + rcx] ; zero-extend unsigned byte into 64-bit rdx
    add rax, rdx                ; accumulate into rax
    inc rcx                     ; rcx++
    cmp rcx, TAR_BLOCK_SIZE     ; rcx < 512? (updates RFLAGS)
    jl .chk_sum_loop            ; Repeat until all 512 header bytes summed

    ; Write checksum as 6 octal digits + '\0' + ' ' at offset 148
    ; e.g. format 6 digits into header_block + 148
    mov rdi, rax                ; Arg1 (RDI) = computed 512B unsigned byte sum
    lea rsi, [header_block + 148] ; Arg2 (RSI) = header_block.chksum[8]
    mov rdx, 7                  ; Arg3 (RDX) = 6 octal digits + NUL at +154
    call format_octal           ; Format checksum into header_block[148..154]
    mov byte [header_block + 155], ' ' ; Trailing space per POSIX ustar checksum convention

    ; Write 512-byte header to archive: sys_write(tar_fd, header_block, 512)
    mov rax, SYS_WRITE          ; rax = 1
    mov rdi, [tar_fd]           ; rdi = archive fd
    mov rsi, header_block       ; rsi = 512B header buffer
    mov rdx, TAR_BLOCK_SIZE     ; rdx = 512
    syscall                     ; Ring-3 -> Ring-0

    ; Stream file contents in blocks of up to 4096 bytes
    mov rbx, r14                ; rbx = remaining bytes to copy
.copy_content_loop:
    test rbx, rbx               ; remaining == 0? (sets ZF)
    jz .content_done            ; Exit copy loop if ZF=1 (all payload bytes copied)

    mov rdx, 4096               ; max chunk size = 4KB
    cmp rbx, rdx                ; Compare remaining RBX vs 4096 (sets CF if RBX < 4096)
    cmovb rdx, rbx              ; branchless min(4096, rbx) via conditional move

    mov rax, SYS_READ           ; sys_read(in_fd, io_buf, rdx)
    mov rdi, [in_fd]            ; Arg1 (RDI) = input file fd
    mov rsi, io_buf             ; Arg2 (RSI) = 4 KiB I/O staging buffer
    syscall                     ; Ring-3 -> Ring-0 sys_read; returns bytes read in RAX

    test rax, rax               ; EOF (0) or error (<0)?
    jle .content_done           ; Stop copying if RAX <= 0

    push rax                    ; preserve bytes read across sys_write
    mov rdx, rax                ; Arg3 (RDX) = bytes read from input file
    mov rax, SYS_WRITE          ; sys_write(tar_fd, io_buf, rax)
    mov rdi, [tar_fd]           ; Arg1 (RDI) = archive fd
    mov rsi, io_buf             ; Arg2 (RSI) = 4 KiB payload chunk
    syscall                     ; Ring-3 -> Ring-0 sys_write
    pop rax                     ; restore bytes read

    sub rbx, rax                ; remaining -= bytes_read
    jmp .copy_content_loop      ; Stream next 4 KiB chunk

.content_done:
    ; Close input file
    mov rax, SYS_CLOSE          ; RAX = 3 (__NR_close)
    mov rdi, [in_fd]            ; Arg1 (RDI) = input file fd
    syscall                     ; Ring-3 -> Ring-0 sys_close(in_fd)

    ; Write padding bytes to align payload to 512-byte boundary
    ; pad_len = (512 - (file_size % 512)) % 512
    mov rax, r14                ; RAX = file_size (low 64 bits of dividend)
    xor rdx, rdx                ; RDX = 0 (high 64 bits of 128-bit dividend RDX:RAX)
    mov rcx, TAR_BLOCK_SIZE     ; RCX = 512 (divisor)
    div rcx                     ; rdx = file_size % 512

    test rdx, rdx               ; Remainder == 0? (already 512-byte aligned)
    jz .no_padding              ; Skip padding write if ZF=1

    mov rbx, TAR_BLOCK_SIZE     ; RBX = 512
    sub rbx, rdx                ; rbx = padding needed (1..511)

    ; Zero io_buf
    mov rdi, io_buf             ; RDI = io_buf destination
    mov rcx, rbx                ; RCX = padding byte count (1..511)
    xor al, al                  ; AL = 0x00 fill byte
    rep stosb                   ; Zero io_buf[0..rbx-1]

    mov rax, SYS_WRITE          ; RAX = 1 (__NR_write)
    mov rdi, [tar_fd]           ; Arg1 (RDI) = archive fd
    mov rsi, io_buf             ; Arg2 (RSI) = zeroed padding bytes
    mov rdx, rbx                ; Arg3 (RDX) = padding length (1..511)
    syscall                     ; Ring-3 -> Ring-0 sys_write

.no_padding:
    inc r12                     ; R12 += 1 (next input file index); updates RFLAGS
    cmp r12, [file_count]       ; Compare R12 vs total file_count
    jl .file_loop               ; Loop to archive next file while R12 < file_count

    ; Write two 512-byte end-of-archive zero blocks (1024 null bytes)
    mov rdi, io_buf             ; RDI = io_buf destination
    mov rcx, 1024               ; RCX = 1024 bytes (2 x 512B EOF blocks)
    xor al, al                  ; AL = 0x00 fill byte
    rep stosb                   ; Zero 1024 bytes in io_buf

    mov rax, SYS_WRITE          ; RAX = 1 (__NR_write)
    mov rdi, [tar_fd]           ; Arg1 (RDI) = archive fd
    mov rsi, io_buf             ; Arg2 (RSI) = 1024 zero bytes
    mov rdx, 1024               ; Arg3 (RDX) = 1024
    syscall                     ; Ring-3 -> Ring-0 sys_write

    ; Close archive
    mov rax, SYS_CLOSE          ; RAX = 3 (__NR_close)
    mov rdi, [tar_fd]           ; Arg1 (RDI) = archive fd
    syscall                     ; Ring-3 -> Ring-0 sys_close(tar_fd)

    mov rsi, msg_create_success ; RSI = success banner string
    mov rdx, msg_create_success_len ; RDX = byte length
    call print_str              ; Write completion message to stdout

    xor rdi, rdi                ; Arg1 (RDI) = exit status 0
    jmp .exit_clean             ; Jump to SYS_EXIT

; ------------------------------------------------------------------------------
; COMMAND: LIST ARCHIVE CONTENTS
; ------------------------------------------------------------------------------
.do_list:
    mov rsi, msg_listing        ; RSI = "[-] Listing contents of archive: "
    call print_cstr             ; Write prefix string
    mov rsi, [argv_tar]     ; RSI = archive filename pointer
    call print_cstr         ; Print archive path
    mov rsi, newline        ; RSI = "\n"
    mov rdx, 1              ; RDX = 1 byte
    call print_str          ; Write trailing newline

    mov rax, SYS_OPEN       ; RAX = 2 (__NR_open)
    mov rdi, [argv_tar]     ; Arg1 (RDI) = archive filename pointer
    mov rsi, O_RDONLY       ; Arg2 (RSI) = 0 (read-only)
    xor rdx, rdx            ; Arg3 (RDX) = 0
    syscall                 ; Ring-3 -> Ring-0 sys_open; returns tar_fd or -errno

    cmp rax, 0              ; Check open status (updates SF, ZF, OF)
    jl .err_open_archive    ; Branch if RAX < 0
    mov [tar_fd], rax       ; Save tar_fd in .bss

.list_loop:
    ; Read 512-byte header block
    mov rax, SYS_READ       ; RAX = 0 (__NR_read)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = tar_fd
    mov rsi, header_block   ; Arg2 (RSI) = 512B header buffer
    mov rdx, TAR_BLOCK_SIZE ; Arg3 (RDX) = 512 bytes
    syscall                 ; Ring-3 -> Ring-0 sys_read; returns bytes read in RAX

    cmp rax, TAR_BLOCK_SIZE ; Verify full 512B header block was read
    jl .list_done           ; EOF or short read -> finish listing

    ; If first byte is 0, end of archive blocks reached
    cmp byte [header_block], 0 ; Check for zeroed EOF tar block (sets ZF=1 if empty name)
    je .list_done           ; End of archive reached when ZF=1

    ; Parse size from octal at offset 124 (12 bytes)
    lea rdi, [header_block + 124] ; Arg1 (RDI) = octal size field
    mov rsi, 12             ; Arg2 (RSI) = 12-byte field length
    call parse_octal        ; Parse octal ASCII -> uint64 in RAX
    mov r14, rax                ; r14 = file size

    ; Print listing item
    mov rsi, msg_adding     ; RSI = "  [+] Adding file: "
    call print_cstr         ; Print item prefix
    mov rsi, header_block       ; filename null-terminated
    call print_cstr         ; Print archived filename
    mov rsi, msg_bytes      ; RSI = " ("
    call print_cstr         ; Print size prefix
    mov rdi, r14            ; Arg1 (RDI) = file size
    call print_u64          ; Print decimal file size
    mov rsi, msg_bytes_close ; RSI = " bytes)\n"
    call print_cstr         ; Print suffix

    ; Skip payload: aligned_size = ((size + 511) / 512) * 512
    lea rax, [r14 + 511]    ; RAX = size + 511 (round up to next 512B block)
    xor rdx, rdx            ; Clear high 64 bits of 128-bit dividend RDX:RAX
    mov rcx, 512            ; RCX = 512-byte tar block size
    div rcx                 ; Unsigned divide: RAX = block count, RDX = remainder
    imul rax, 512               ; rax = bytes to skip in archive

    test rax, rax           ; Zero-byte file? (sets ZF=1 if RAX == 0)
    jz .list_loop           ; No payload blocks to seek past when ZF=1

    ; Seek past payload: sys_lseek(tar_fd, rax, SEEK_CUR)
    mov rdx, SEEK_CUR       ; Arg3 (RDX) = 1 (relative to current file offset)
    mov rsi, rax            ; Arg2 (RSI) = aligned payload bytes to skip
    mov rdi, [tar_fd]       ; Arg1 (RDI) = tar_fd
    mov rax, SYS_LSEEK      ; RAX = 8 (__NR_lseek)
    syscall                 ; Ring-3 -> Ring-0 sys_lseek; advances file cursor

    jmp .list_loop          ; Read next 512B header block

.list_done:
    mov rax, SYS_CLOSE      ; RAX = 3 (__NR_close)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = tar_fd
    syscall                 ; Ring-3 -> Ring-0 sys_close(tar_fd)

    xor rdi, rdi            ; Arg1 (RDI) = exit code 0
    jmp .exit_clean         ; Jump to SYS_EXIT

; ------------------------------------------------------------------------------
; COMMAND: EXTRACT ARCHIVE CONTENTS
; ------------------------------------------------------------------------------
.do_extract:
    mov rsi, msg_extracting ; RSI = "[-] Extracting contents from archive: "
    call print_cstr         ; Write prefix
    mov rsi, [argv_tar]     ; RSI = archive path
    call print_cstr         ; Write archive path
    mov rsi, newline        ; RSI = "\n"
    mov rdx, 1              ; RDX = 1 byte
    call print_str          ; Write trailing newline

    mov rax, SYS_OPEN       ; RAX = 2 (__NR_open)
    mov rdi, [argv_tar]     ; Arg1 (RDI) = archive path
    mov rsi, O_RDONLY       ; Arg2 (RSI) = 0 (O_RDONLY)
    xor rdx, rdx            ; Arg3 (RDX) = 0
    syscall                 ; Ring-3 -> Ring-0 sys_open; returns tar_fd

    cmp rax, 0              ; Check open result (updates SF, ZF, OF)
    jl .err_open_archive    ; Exit with error if RAX < 0
    mov [tar_fd], rax       ; Save tar_fd in .bss

.extract_loop:
    mov rax, SYS_READ       ; RAX = 0 (__NR_read)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = tar_fd
    mov rsi, header_block   ; Arg2 (RSI) = 512B header buffer
    mov rdx, TAR_BLOCK_SIZE ; Arg3 (RDX) = 512 bytes
    syscall                 ; Ring-3 -> Ring-0 sys_read

    cmp rax, TAR_BLOCK_SIZE ; Full 512B header read?
    jl .extract_done        ; EOF or short read -> finish extraction

    cmp byte [header_block], 0 ; Check for zeroed EOF block (sets ZF)
    je .extract_done        ; End of archive reached when ZF=1

    ; Parse file size
    lea rdi, [header_block + 124] ; Arg1 (RDI) = octal size field
    mov rsi, 12             ; Arg2 (RSI) = 12 bytes
    call parse_octal        ; Parse octal -> uint64 in RAX
    mov r14, rax                ; r14 = file size

    ; Open extracted output file: sys_open(filename, O_CREAT_WRTRUNC, 0644)
    mov rax, SYS_OPEN       ; RAX = 2 (__NR_open)
    mov rdi, header_block       ; filename
    mov rsi, O_CREAT_WRTRUNC ; Arg2 (RSI) = O_WRONLY|O_CREAT|O_TRUNC (577)
    mov rdx, 420                ; 0644
    syscall                 ; Ring-3 -> Ring-0 sys_open; returns out_fd

    cmp rax, 0              ; Check fd >= 0
    jl .extract_done        ; Stop extraction if output file cannot be opened
    mov [out_fd], rax       ; Save output fd in .bss [out_fd]

    ; Copy r14 bytes from tar_fd to out_fd
    mov rbx, r14            ; RBX = remaining payload bytes to extract
.copy_extracted_data:
    test rbx, rbx           ; Any bytes left? (sets ZF=1 if RBX == 0)
    jz .extract_file_done   ; Finish file if ZF=1

    mov rdx, 4096           ; Max chunk size = 4 KiB
    cmp rbx, rdx            ; Compare RBX vs 4096 (sets CF if RBX < 4096)
    cmovb rdx, rbx          ; Branchless min(4096, rbx) via CMOVB

    mov rax, SYS_READ       ; RAX = 0 (__NR_read)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = archive fd
    mov rsi, io_buf         ; Arg2 (RSI) = 4 KiB staging buffer
    syscall                 ; Ring-3 -> Ring-0 sys_read; returns bytes read in RAX

    test rax, rax           ; EOF or error?
    jle .extract_file_done  ; Stop if RAX <= 0

    push rax                ; Save bytes read across sys_write
    mov rdx, rax            ; Arg3 (RDX) = bytes read
    mov rax, SYS_WRITE      ; RAX = 1 (__NR_write)
    mov rdi, [out_fd]       ; Arg1 (RDI) = output file fd
    mov rsi, io_buf         ; Arg2 (RSI) = staging buffer
    syscall                 ; Ring-3 -> Ring-0 sys_write
    pop rax                 ; Restore bytes read into RAX

    sub rbx, rax            ; Decrement remaining bytes (RBX -= RAX)
    jmp .copy_extracted_data ; Continue copying next chunk

.extract_file_done:
    mov rax, SYS_CLOSE      ; RAX = 3 (__NR_close)
    mov rdi, [out_fd]       ; Arg1 (RDI) = extracted file fd
    syscall                 ; Ring-3 -> Ring-0 sys_close(out_fd)

    ; Print extracted confirmation
    mov rsi, msg_extracted_file ; RSI = "  [+] Extracted: "
    call print_cstr         ; Print prefix
    mov rsi, header_block   ; RSI = extracted filename
    call print_cstr         ; Print filename
    mov rsi, msg_bytes      ; RSI = " ("
    call print_cstr         ; Print separator
    mov rdi, r14            ; Arg1 (RDI) = extracted file size
    call print_u64          ; Print decimal byte count
    mov rsi, msg_bytes_close ; RSI = " bytes)\n"
    call print_cstr         ; Print suffix

    ; Skip remaining padding in archive to next 512-byte boundary
    mov rax, r14            ; RAX = file size (dividend)
    xor rdx, rdx            ; RDX = 0 (upper 64 bits of RDX:RAX)
    mov rcx, 512            ; RCX = 512 (block size)
    div rcx                     ; rdx = size % 512

    test rdx, rdx           ; Check if remainder == 0 (sets ZF)
    jz .extract_loop        ; No padding to skip when ZF=1

    mov rbx, 512            ; RBX = 512
    sub rbx, rdx                ; padding to skip

    mov rax, SYS_LSEEK      ; RAX = 8 (__NR_lseek)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = archive fd
    mov rsi, rbx            ; Arg2 (RSI) = padding bytes (1..511)
    mov rdx, SEEK_CUR       ; Arg3 (RDX) = 1 (SEEK_CUR)
    syscall                 ; Ring-3 -> Ring-0 sys_lseek past block padding

    jmp .extract_loop       ; Read next header block

.extract_done:
    mov rax, SYS_CLOSE      ; RAX = 3 (__NR_close)
    mov rdi, [tar_fd]       ; Arg1 (RDI) = tar_fd
    syscall                 ; Ring-3 -> Ring-0 sys_close(tar_fd)

    xor rdi, rdi            ; Arg1 (RDI) = exit code 0
    jmp .exit_clean         ; Jump to SYS_EXIT

; ------------------------------------------------------------------------------
; Error Handlers
; ------------------------------------------------------------------------------
.err_open_archive:
.err_open_file:
    mov rsi, msg_err_open   ; RSI = open error message
    mov rdx, msg_err_open_len ; RDX = message length
    call print_str          ; Write error to stdout
    mov rdi, 1              ; Arg1 (RDI) = exit code 1
    jmp .exit_clean         ; Jump to SYS_EXIT

.err_stat:
    mov rsi, msg_err_stat   ; RSI = fstat error message
    mov rdx, msg_err_stat_len ; RDX = message length
    call print_str          ; Write error to stdout
    mov rdi, 1              ; Arg1 (RDI) = exit code 1
    jmp .exit_clean         ; Jump to SYS_EXIT

.exit_clean:
    mov rax, SYS_EXIT       ; RAX = 60 (__NR_exit); RDI holds exit status
    syscall                 ; Ring-3 -> Ring-0 process termination

; ------------------------------------------------------------------------------
; Helper Functions
; ------------------------------------------------------------------------------
str_eq:
    ; Checks null-terminated string equality: rdi vs rsi -> rax (1 if equal, 0 if not)
    push rbx                ; Save callee-saved RBX on stack (RSP -= 8)
.cmp_loop:
    mov al, [rdi]           ; Load byte from string 1 into AL
    mov bl, [rsi]           ; Load byte from string 2 into BL
    cmp al, bl              ; Compare AL vs BL (updates RFLAGS)
    jne .not_equal          ; Mismatch (ZF=0) -> return 0
    test al, al             ; Both equal and NUL? (sets ZF=1 if '\0')
    jz .equal               ; End of both strings -> return 1
    inc rdi                 ; Advance string 1 pointer
    inc rsi                 ; Advance string 2 pointer
    jmp .cmp_loop           ; Compare next byte pair
.equal:
    mov rax, 1              ; Return 1 (strings match)
    pop rbx                 ; Restore RBX (RSP += 8)
    ret                     ; Return to caller
.not_equal:
    xor rax, rax            ; Return 0 (mismatch); clears ZF=1
    pop rbx                 ; Restore RBX
    ret                     ; Return to caller

copy_cstr_limit_100:
    ; Copies null-terminated string from RSI to RDI, max 99 chars + 0
    push rcx                ; Save RCX on stack
    xor rcx, rcx            ; RCX = 0 (byte index)
.copy_l:
    cmp rcx, 99             ; Check index vs 99-char limit
    jge .copy_end           ; Cap at 99 chars if RCX >= 99
    mov al, [rsi + rcx]     ; Load source byte [RSI + RCX] into AL
    mov [rdi + rcx], al     ; Store into destination [RDI + RCX]
    test al, al             ; Was copied byte NUL? (sets ZF=1 if 0)
    jz .copy_done           ; Done if NUL copied
    inc rcx                 ; RCX += 1
    jmp .copy_l             ; Copy next byte
.copy_end:
    mov byte [rdi + 99], 0  ; Force NUL terminator at byte 99 on truncation
.copy_done:
    pop rcx                 ; Restore RCX
    ret                     ; Return to caller

format_octal:
    ; Formats unsigned integer in RDI as octal string of RDX characters into RSI
    ; Writes (RDX - 1) octal digits followed by a null terminator byte.
    push rbx                ; Save callee-saved RBX
    push rcx                ; Save RCX
    push rdx                ; Save RDX
    push rdi                ; Save RDI
    push rsi                ; Save RSI

    mov rcx, rdx            ; RCX = total field width (digits + NUL)
    dec rcx                     ; number of digits
    mov byte [rsi + rcx], 0     ; null terminator

    mov rax, rdi            ; RAX = unsigned value to encode in base-8
.oct_loop:
    dec rcx                 ; Move write index leftward (right-to-left)
    mov rbx, rax            ; Copy value to RBX
    and rbx, 7              ; Extract lowest 3 bits (octal digit 0..7)
    add bl, '0'             ; Convert 0..7 to ASCII '0'..'7'
    mov [rsi + rcx], bl     ; Write ASCII octal digit at [RSI + RCX]
    shr rax, 3              ; Logical shift right by 3 bits (divide by 8)
    test rcx, rcx           ; Filled all digit positions? (sets ZF=1 when RCX == 0)
    jnz .oct_loop           ; Continue leading-zero padding until RCX == 0

    pop rsi                 ; Restore RSI
    pop rdi                 ; Restore RDI
    pop rdx                 ; Restore RDX
    pop rcx                 ; Restore RCX
    pop rbx                 ; Restore RBX
    ret                     ; Return to caller

parse_octal:
    ; Parses octal string in RDI (length in RSI) -> RAX (uint64)
    push rbx                ; Save callee-saved RBX
    push rcx                ; Save RCX
    push rdx                ; Save RDX

    xor rax, rax            ; RAX = 0 (uint64 accumulator)
    xor rcx, rcx            ; RCX = 0 (byte index)
.po_loop:
    cmp rcx, rsi            ; Reached field width RSI?
    jge .po_done            ; Exit if RCX >= RSI
    movzx rdx, byte [rdi + rcx] ; Zero-extend unsigned byte [RDI + RCX] into 64-bit RDX
    cmp dl, '0'             ; Below ASCII '0'? (e.g. space or NUL)
    jl .po_skip             ; Skip non-octal byte
    cmp dl, '7'             ; Above ASCII '7'?
    jg .po_skip             ; Skip non-octal byte
    shl rax, 3              ; Multiply accumulator by 8 (RAX <<= 3)
    sub dl, '0'             ; Convert ASCII '0'..'7' to 0..7
    add rax, rdx            ; Accumulate digit into RAX
.po_skip:
    inc rcx                 ; RCX += 1
    jmp .po_loop            ; Parse next byte

.po_done:
    pop rdx                 ; Restore RDX
    pop rcx                 ; Restore RCX
    pop rbx                 ; Restore RBX
    ret                     ; Return parsed uint64 in RAX

print_str:
    mov rax, SYS_WRITE      ; RAX = 1 (__NR_write); caller supplies RSI=buf, RDX=len
    mov rdi, STDOUT_FILENO  ; Arg1 (RDI) = 1 (stdout)
    syscall                 ; Ring-3 -> Ring-0 sys_write(1, rsi, rdx)
    ret                     ; Return to caller

print_cstr:
    push rdi                ; Save RDI across strlen + write
    push rsi                ; Save RSI
    push rdx                ; Save RDX
    push rcx                ; Save RCX

    xor rcx, rcx            ; RCX = 0 (string length counter)
.c_len:
    cmp byte [rsi + rcx], 0 ; Test [RSI + RCX] == '\0' (sets ZF=1 at NUL)
    je .c_write             ; Exit length scan when ZF=1
    inc rcx                 ; RCX += 1
    jmp .c_len              ; Check next byte

.c_write:
    mov rax, SYS_WRITE      ; RAX = 1 (__NR_write)
    mov rdi, STDOUT_FILENO  ; Arg1 (RDI) = 1 (stdout)
    mov rdx, rcx            ; Arg3 (RDX) = computed string length
    syscall                 ; Ring-3 -> Ring-0 sys_write(1, rsi, rdx)

    pop rcx                 ; Restore RCX
    pop rdx                 ; Restore RDX
    pop rsi                 ; Restore RSI
    pop rdi                 ; Restore RDI
    ret                     ; Return to caller

print_u64:
    push rbx                ; Save callee-saved RBX
    push rcx                ; Save RCX
    push rdx                ; Save RDX
    push rsi                ; Save RSI
    push rdi                ; Save RDI

    mov rax, rdi            ; RAX = uint64 value (dividend)
    lea rsi, [num_buf + 31] ; RSI = end of 32-byte scratch buffer (builds digits right-to-left)
    mov byte [rsi], 0       ; Write NUL terminator at num_buf[31]
    mov rbx, 10             ; RBX = 10 (decimal divisor)
    xor rcx, rcx            ; RCX = 0 (digit count)

    test rax, rax           ; Is input == 0? (sets ZF=1 if RAX == 0)
    jnz .u64_loop           ; If non-zero, extract decimal digits
    dec rsi                 ; Step cursor back 1 byte
    mov byte [rsi], '0'     ; Write ASCII '0'
    inc rcx                 ; Digit count = 1
    jmp .u64_write          ; Jump to sys_write

.u64_loop:
    xor rdx, rdx            ; Clear high 64 bits of 128-bit dividend RDX:RAX
    div rbx                 ; Unsigned divide RDX:RAX by 10: quotient->RAX, remainder->RDX
    add dl, '0'             ; Convert remainder 0..9 to ASCII '0'..'9'
    dec rsi                 ; Move write pointer leftward
    mov [rsi], dl           ; Store ASCII digit at [RSI]
    inc rcx                 ; Digit count += 1
    test rax, rax           ; Quotient == 0? (updates ZF)
    jnz .u64_loop           ; Continue while RAX != 0

.u64_write:
    mov rax, SYS_WRITE      ; RAX = 1 (__NR_write)
    mov rdi, STDOUT_FILENO  ; Arg1 (RDI) = 1 (stdout)
    mov rdx, rcx            ; Arg3 (RDX) = digit count
    syscall                 ; Ring-3 -> Ring-0 sys_write(1, rsi, rdx)

    pop rdi                 ; Restore RDI
    pop rsi                 ; Restore RSI
    pop rdx                 ; Restore RDX
    pop rcx                 ; Restore RCX
    pop rbx                 ; Restore RBX
    ret                     ; Return to caller
