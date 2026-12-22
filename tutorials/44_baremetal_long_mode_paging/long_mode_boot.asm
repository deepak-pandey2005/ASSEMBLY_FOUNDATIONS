; ==============================================================================
; tutorials/44_baremetal_long_mode_paging/long_mode_boot.asm
; Bare-Metal 512-Byte MBR Boot Sector:
;   16-bit Real Mode -> GDT -> 32-bit Protected Mode -> 4-Level Paging -> 64-bit Long Mode
; Assemble: nasm -f bin long_mode_boot.asm -o long_mode_boot.bin
; ==============================================================================
;
; CPU MODE TRANSITION & 4-LEVEL PAGING VISUAL:
; +----------------------------------------------------------------------------+
; | [1] 16-bit Real Mode (CS:IP = 0x0000:0x7C00, BIOS MBR)                     |
; |      cli; zero DS/ES/SS; SP = 0x7C00                                       |
; |      Zero 16 KB @ 0x1000..0x4FFF (rep stosd)                               |
; |      Build Identity Map (first 2 MiB):                                     |
; |        CR3 -> PML4[0]@0x1000 -> PDPT[0]@0x2000 -> PD[0]@0x3000 (PS=1,2MiB) |
; | [2] Enable Long Mode Control Registers:                                    |
; |      CR4.PAE (bit 5) = 1  -->  CR3 = 0x1000  -->  IA32_EFER.LME (bit 8) = 1|
; |      lgdt [gdt64_desc]    -->  CR0.PG (31) | CR0.PE (0) = 1 (LMA=1 active) |
; | [3] Far Jump `jmp 0x08:long_mode64` (loads CS with 64-bit L=1 descriptor)  |
; | [4] 64-bit Long Mode: DS/ES/SS = 0x10; writes "64" to VGA 0xB8000; hlt     |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte 64-Bit Virtual Address Translation (4-Level Paging):
;  [63..48 SignExt | 47..39 PML4(9b) | 38..30 PDPT(9b) | 29..21 PD(9b) | 20..12 PT(9b) | 11..0 Offset(12b)]
; ==============================================================================

BITS 16
ORG 0x7C00

start16:
    cli                             ; Disable maskable interrupts during mode switch
    xor ax, ax                      ; AX = 0
    mov ds, ax                      ; DS = 0x0000 (flat Real Mode base)
    mov es, ax                      ; ES = 0x0000 (for rep stosd destination ES:DI)
    mov ss, ax                      ; SS = 0x0000
    mov sp, 0x7C00                  ; Stack grows downward below boot sector @ 0x7C00

    ; Zero 16 KB for 4-level page tables at 0x1000..0x4FFF (4096 dwords)
    mov di, 0x1000                  ; ES:DI = 0x0000:0x1000 (PML4 base)
    mov cx, 0x1000                  ; CX = 4096 dwords (4096 * 4 = 16384 bytes)
    xor eax, eax                    ; EAX = 0
    rep stosd                       ; Zero 16 KB in one hardware string loop

    ; Identity-map first 2 MiB using a single 2 MiB huge page in PD:
    ;   PML4[0] -> 0x2003 (PDPT at 0x2000 | Present(1) | RW(2))
    ;   PDPT[0] -> 0x3003 (PD   at 0x3000 | Present(1) | RW(2))
    ;   PD[0]   -> 0x0083 (0x000000 | Present(1) | RW(2) | PS 2MiB bit 7(0x80))
    mov dword [0x1000], 0x2003      ; PML4E[0] points to PDPT @ 0x2000
    mov dword [0x2000], 0x3003      ; PDPTE[0] points to PD   @ 0x3000
    mov dword [0x3000], 0x0083      ; PDE[0]   maps physical [0x000000..0x1FFFFF]

    ; Enable PAE (CR4.PAE = bit 5) — required before enabling Long Mode paging
    mov eax, cr4
    or  eax, (1 << 5)               ; Set bit 5 (Physical Address Extension)
    mov cr4, eax

    ; Load PML4 physical base address into CR3 (PDBR)
    mov eax, 0x1000                 ; Physical address of PML4
    mov cr3, eax                    ; Flushes TLB & sets page table root

    ; Enable Long Mode (IA32_EFER MSR 0xC0000080, bit 8 = LME)
    mov ecx, 0xC0000080             ; ECX = IA32_EFER MSR index
    rdmsr                           ; Read 64-bit MSR into EDX:EAX
    or  eax, (1 << 8)               ; Set LME (Long Mode Enable, bit 8)
    wrmsr                           ; Write EDX:EAX back to IA32_EFER

    ; Load 64-bit GDT and enable Protected Mode (PE=1) + Paging (PG=1)
    lgdt [gdt64_desc]               ; Load GDTR with 64-bit GDT limit & base
    mov eax, cr0
    or  eax, 0x80000001             ; Set CR0.PG (bit 31) and CR0.PE (bit 0)
    mov cr0, eax                    ; CPU enters IA-32e Compatibility Mode (LMA=1)

    ; Far jump into 64-bit Long Mode code segment (selector 0x08 -> GDT[1], L=1)
    jmp 0x08:long_mode64            ; Reloads CS & flushes prefetch queue -> 64-bit mode

BITS 64
long_mode64:
    mov ax, 0x10                    ; Selector 0x10 = GDT[2] (64-bit Data segment)
    mov ds, ax                      ; Reload data segment registers
    mov es, ax
    mov ss, ax
    ; Write "64" in bright green (attr 0x0A) to VGA text buffer 0xB8000
    mov dword [0xB8000], 0x0A340A36 ; Little-endian: '6'(0x36),0x0A,'4'(0x34),0x0A
.halt:
    hlt                             ; Halt CPU until next interrupt (NMI/reset)
    jmp .halt                       ; Loop if woken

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
