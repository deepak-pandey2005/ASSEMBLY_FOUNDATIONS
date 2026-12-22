; ==============================================================================
; tutorials/50_uefi_pe32plus_bootloader/bootx64.asm
; Handcrafted UEFI 64-Bit PE32+ EFI Application (BOOTX64.EFI) in Pure NASM
; Zero linker, zero C runtime — directly emits valid DOS + PE32+ (0x020B) EFI!
; ==============================================================================
;
; UEFI PE32+ BOOTLOADER EXECUTION & MEMORY LAYOUT VISUAL:
; +----------------------------------------------------------------------------+
; | File Layout (1536 bytes = 0x600):                                          |
; |   [0x000..0x1FF] Headers: DOS MZ -> PE\0\0 (0x8664) -> PE32+ (0x020B)      |
; |                  Subsystem=10 (EFI_APPLICATION), EntryPoint RVA=0x1000     |
; |   [0x200..0x3FF] .text section (mapped by UEFI loader -> RVA 0x1000)       |
; |   [0x400..0x5FF] .data section (mapped by UEFI loader -> RVA 0x2000)       |
; +----------------------------------------------------------------------------+
; | UEFI Firmware -> efi_main(RCX = ImageHandle, RDX = *EFI_SYSTEM_TABLE):     |
; |   1. `sub rsp, 40`  --> 32B MS x64 shadow space + 8B stack 16B-alignment   |
; |   2. RAX = [RDX + 64]  (SystemTable->ConOut protocol pointer)              |
; |   3. RCX = RAX         (arg1: *EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL `This`)     |
; |      RDX = &msg_uefi   (arg2: UTF-16LE string at RVA 0x2000)               |
; |      call [RAX + 8]    (ConOut->OutputString(ConOut, msg_uefi))            |
; |   4. xor eax, eax      (return EFI_SUCCESS = 0; add rsp, 40; ret)          |
; +----------------------------------------------------------------------------+
; ==============================================================================
BITS 64
ORG 0x0000

; --- 1. DOS Header (64 bytes) ---
dos_hdr:
    dw 0x5A4D                           ; "MZ"
    times 58 db 0
    dd pe_hdr                           ; e_lfanew -> offset of PE signature

; --- 2. PE Signature + COFF Header (24 bytes) ---
pe_hdr:
    db 'P', 'E', 0, 0
    dw 0x8664                           ; Machine: AMD64
    dw 2                                ; NumberOfSections: .text, .data
    dd 0                                ; TimeDateStamp
    dd 0                                ; PointerToSymbolTable
    dd 0                                ; NumberOfSymbols
    dw opt_hdr_end - opt_hdr            ; SizeOfOptionalHeader
    dw 0x202E                           ; Characteristics (EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE)

; --- 3. PE32+ Optional Header (240 bytes) ---
opt_hdr:
    dw 0x020B                           ; Magic: PE32+ (64-bit)
    db 0, 0
    dd code_end - code_start            ; SizeOfCode
    dd data_end - data_start            ; SizeOfInitializedData
    dd 0                                ; SizeOfUninitializedData
    dd 0x1000                           ; AddressOfEntryPoint (.text RVA)
    dd 0x1000                           ; BaseOfCode
    dq 0x100000                         ; ImageBase
    dd 0x1000                           ; SectionAlignment
    dd 0x200                            ; FileAlignment
    dw 0, 0, 0, 0, 0, 0
    dd 0                                ; Win32VersionValue
    dd 0x3000                           ; SizeOfImage
    dd 0x200                            ; SizeOfHeaders
    dd 0                                ; CheckSum
    dw 10                               ; Subsystem: EFI_APPLICATION (10)
    dw 0                                ; DllCharacteristics
    dq 0x10000, 0x1000, 0x10000, 0x1000 ; Stack/Heap sizes
    dd 0                                ; LoaderFlags
    dd 16                               ; NumberOfRvaAndSizes
    times 16 dq 0                       ; DataDirectories
opt_hdr_end:

; --- 4. Section Headers (2 x 40 bytes) ---
    ; .text
    db ".text", 0, 0, 0
    dd code_end - code_start            ; VirtualSize
    dd 0x1000                           ; VirtualAddress
    dd 0x200                            ; SizeOfRawData
    dd 0x200                            ; PointerToRawData
    dd 0, 0, 0
    dd 0x60000020                       ; CODE | EXECUTE | READ
    ; .data
    db ".data", 0, 0, 0
    dd data_end - data_start
    dd 0x2000
    dd 0x200
    dd 0x400
    dd 0, 0, 0
    dd 0xC0000040                       ; INITIALIZED_DATA | READ | WRITE

    times 0x200 - ($ - $$) db 0

; --- 5. .text Section (File offset 0x200, RVA 0x1000) ---
code_start:
efi_main:
    ; Microsoft x64 UEFI ABI:
    ;   Inputs: RCX = EFI_HANDLE ImageHandle, RDX = *EFI_SYSTEM_TABLE
    ;   Caller pushes 8B return RIP -> RSP is (16n + 8); `sub rsp, 40` restores
    ;   16-byte stack alignment AND reserves 32 bytes of callee shadow space.
    sub rsp, 40                     ; 32B MS x64 home/shadow space + 8B alignment
    mov rax, [rdx + 64]             ; Load SystemTable->ConOut (offset 64 in EFI_SYSTEM_TABLE)
    mov rcx, rax                    ; arg1 (RCX): ConOut (`This` pointer)
    lea rdx, [rel msg_uefi]         ; arg2 (RDX): RIP-relative ptr to UTF-16LE string
    call [rax + 8]                  ; Indirect call: ConOut->OutputString(ConOut, msg)
    xor eax, eax                    ; RAX = 0 (EFI_SUCCESS; 32-bit xor zero-extends RAX)
    add rsp, 40                     ; Release shadow space + alignment padding
    ret                             ; Return EFI_SUCCESS to UEFI Boot Manager
code_end:
    times 0x400 - ($ - $$) db 0

; --- 6. .data Section (File offset 0x400, RVA 0x2000) ---
data_start:
msg_uefi:
    dw '[','U','E','F','I',' ','6','4',']',' ','P','E','3','2','+',' ','O','K', 13, 10, 0
data_end:
    times 0x600 - ($ - $$) db 0
