; ==============================================================================
; tutorials/44_baremetal_long_mode_paging/long_mode_boot.asm
; Bare-Metal 512-Byte MBR Boot Sector:
;   16-bit Real Mode -> GDT -> 32-bit Protected Mode -> 4-Level Paging -> 64-bit Long Mode
; Assemble: nasm -f bin long_mode_boot.asm -o long_mode_boot.bin
; ==============================================================================
; Byte-by-Byte 64-Bit Virtual Address Translation (4-Level Paging):
;  [63..48 SignExt | 47..39 PML4(9b) | 38..30 PDPT(9b) | 29..21 PD(9b) | 20..12 PT(9b) | 11..0 Offset(12b)]
; ==============================================================================

BITS 16
ORG 0x7C00

start16:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    ; Zero 16 KB for 4-level page tables at 0x1000..0x4FFF
    mov di, 0x1000
    mov cx, 0x1000
    xor eax, eax
    rep stosd

    ; Identity-map first 2 MiB using a single 2 MiB huge page in PD:
    ;   PML4[0] -> 0x2003 (PDPT at 0x2000 | Present | RW)
    ;   PDPT[0] -> 0x3003 (PD   at 0x3000 | Present | RW)
    ;   PD[0]   -> 0x0083 (0x000000 | Present | RW | PS 2MiB bit 7)
    mov dword [0x1000], 0x2003
    mov dword [0x2000], 0x3003
    mov dword [0x3000], 0x0083

    ; Enable PAE (CR4.PAE = bit 5)
    mov eax, cr4
    or  eax, (1 << 5)
    mov cr4, eax

    ; Load PML4 base into CR3
    mov eax, 0x1000
    mov cr3, eax

    ; Enable Long Mode (IA32_EFER MSR 0xC0000080, bit 8 = LME)
    mov ecx, 0xC0000080
    rdmsr
    or  eax, (1 << 8)
    wrmsr

    ; Load 64-bit GDT and enable Protected Mode (PE=1) + Paging (PG=1)
    lgdt [gdt64_desc]
    mov eax, cr0
    or  eax, 0x80000001
    mov cr0, eax

    ; Far jump into 64-bit Long Mode code segment (selector 0x08)
    jmp 0x08:long_mode64

BITS 64
long_mode64:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    ; Write "64" in bright green to VGA text buffer 0xB8000
    mov dword [0xB8000], 0x0A340A36
.halt:
    hlt
    jmp .halt

align 8
gdt64:
    dq 0x0000000000000000               ; 0x00: Null descriptor
    dq 0x00AF9A000000FFFF               ; 0x08: 64-bit Code (L=1, P=1, DPL=0, RX)
    dq 0x00CF92000000FFFF               ; 0x10: 64-bit Data (P=1, RW)
gdt64_desc:
    dw $ - gdt64 - 1
    dd gdt64

times 510 - ($ - $$) db 0
dw 0xAA55
