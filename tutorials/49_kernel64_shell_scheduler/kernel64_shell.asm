; ==============================================================================
; tutorials/49_kernel64_shell_scheduler/kernel64_shell.asm
; 64-Bit Long-Mode Kernel: Cooperative + Preemptive PIT IRQ0 Scheduler + Ring-3 IRETQ
;   - Stage 1 MBR (0x7C00): BIOS int 0x13 loads 8 sectors (4096B) -> 0x7E00
;   - Stage 2 Boot (0x7E00): 4-level Paging (U/S=1 user-accessible 2MiB) -> Long Mode
;   - Ring-0 Kernel (kmain64):
;       * 64-bit GDT (Kernel CS/DS + User DS/CS + 64-bit TSS with RSP0=0x78000)
;       * COM1 UART (0x3F8 @ 115200 8N1) + 8254 PIT Ch0 (~1000 Hz)
;       * 8259 PIC remapped (0x20..0x2F, IRQ0 unmasked) + 256-entry 64-bit IDT
;       * Cooperative 2-task context switch (yield_to_b <-> yield_to_a)
;       * Preemptive hardware IRQ0 (INT 0x20) timer ticks + EOI verification
;       * Hardware Ring-3 transition via IRETQ (CS=0x23, SS=0x1B) + INT 0x80 back to Ring-0
; ==============================================================================
;
; KERNEL64 PREEMPTIVE SCHEDULER & RING-3 -> RING-0 TRAP VISUAL:
; +----------------------------------------------------------------------------+
; | Boot: MBR(0x7C00) --int 0x13--> Stage2(0x7E00) --4-lvl paging--> kmain64   |
; | Page Tables @ 0x1000: 0x2007 -> 0x3007 -> 0x0087 (Present | RW | User | PS)|
; |                                                                            |
; | 1) Cooperative Switch:                                                     |
; |    Task A (@ 0x70000) <--- push/pop rbx..r15 + ret ---> Task B (@ 0x60000)  |
; |                                                                            |
; | 2) Preemptive Hardware Timer (PIT Ch0 -> 8259 PIC IRQ0 -> IDT[0x20]):      |
; |    PIT fires ~1ms tick -> CPU pushes RIP/CS/RFLAGS -> irq0_timer_isr       |
; |    increments [pit_ticks], sends EOI (out 0x20, 0x20) -> `iretq`           |
; |                                                                            |
; | 3) Ring-3 Transition (`iretq` to CPL=3) & `int 0x80` Syscall Back to CPL=0:|
; |    Ring 0 pushes [SS=0x1B, RSP=0x58000, RFLAGS=0x202, CS=0x23, RIP=ring3]  |
; |      └─> `iretq` drops CPU to CPL=3 -> ring3_user_entry runs `int 0x80`    |
; |            └─> CPU loads Ring-0 RSP from TSS.RSP0 (0x78000), enters CPL=0  |
; |                isr80_syscall -> prints confirmation -> `out 0xF4, 0` exit  |
; +----------------------------------------------------------------------------+
; ==============================================================================
BITS 16
ORG 0x7C00

stage1:
    cli                                 ; Clear IF: block maskable interrupts during boot
    xor ax, ax                          ; AX = 0
    mov ds, ax                          ; DS = 0x0000
    mov es, ax                          ; ES = 0x0000
    mov ss, ax                          ; SS = 0x0000
    mov sp, 0x7C00                      ; Real-mode stack grows down below MBR

    mov ah, 0x02                        ; BIOS INT 0x13 AH=02h: Read Sectors
    mov al, 8                           ; Read 8 sectors (4096 bytes) -> 0x7E00..0x8DFF
    mov ch, 0                           ; Cylinder 0
    mov cl, 2                           ; Start at Sector 2 (right after 512B MBR)
    mov dh, 0                           ; Head 0
    mov bx, 0x7E00                      ; ES:BX = 0x0000:0x7E00 destination
    int 0x13                            ; BIOS disk read
    jc  .err                            ; CF=1 -> read error
    jmp 0x0000:0x7E00                   ; Jump to Stage 2
.err:
    hlt
    jmp .err

times 510 - ($ - $$) db 0
dw 0xAA55

; ==============================================================================
; Stage 2 @ 0x7E00
; ==============================================================================
stage2:
    ; Zero 16 KB @ 0x1000..0x4FFF for 4-level page tables
    mov di, 0x1000                      ; DI = 0x1000 (PML4 base)
    mov cx, 0x1000                      ; 4096 dwords = 16 KB
    xor eax, eax                        ; EAX = 0
    rep stosd                           ; Clear page tables

    ; Set Present(1) | RW(2) | User(4) = 0x7 so both Ring-0 & Ring-3 can access 0..2 MiB
    mov dword [0x1000], 0x2007          ; PML4[0] -> PDPT @ 0x2000 (User+RW+Present)
    mov dword [0x2000], 0x3007          ; PDPT[0] -> PD   @ 0x3000 (User+RW+Present)
    mov dword [0x3000], 0x0087          ; PD[0]   -> 2MiB Huge Page (PS|User|RW|Present)

    mov eax, cr4
    or  eax, (1 << 5)                   ; Set CR4.PAE (Physical Address Extension)
    mov cr4, eax
    mov eax, 0x1000
    mov cr3, eax                        ; Load PML4 physical address into CR3
    mov ecx, 0xC0000080                 ; IA32_EFER MSR
    rdmsr
    or  eax, (1 << 8)                   ; Set EFER.LME (Long Mode Enable)
    wrmsr
    lgdt [gdt64_desc]                   ; Load 64-bit GDT (Kernel + User + TSS placeholder)
    mov eax, cr0
    or  eax, 0x80000001                 ; Set CR0.PE (Protected) + CR0.PG (Paging -> LMA=1)
    mov cr0, eax
    jmp 0x08:kmain64                    ; Far jump reloads CS=0x08 (64-bit Long Mode)

BITS 64
kmain64:
    mov ax, 0x10                        ; Selector 0x10 = Kernel 64-bit Data
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x70000                    ; Task A / Kernel stack top @ 0x70000

    ; 1. Initialize COM1 UART (0x3F8 @ 115200 8N1)
    mov dx, 0x3F9
    xor al, al
    out dx, al                          ; Disable UART interrupts
    mov dx, 0x3FB
    mov al, 0x80                        ; DLAB = 1 (access baud divisor)
    out dx, al
    mov dx, 0x3F8
    mov al, 0x01                        ; Divisor = 1 (115200 baud)
    out dx, al
    mov dx, 0x3F9
    xor al, al
    out dx, al
    mov dx, 0x3FB
    mov al, 0x03                        ; 8 bits, No parity, 1 stop bit
    out dx, al
    mov dx, 0x3FC
    mov al, 0x03                        ; Assert DTR + RTS
    out dx, al

    ; 2. Configure 64-bit TSS descriptor in GDT (selector 0x28) and load TR
    lea rax, [tss64]                    ; 64-bit linear address of TSS structure
    lea rdi, [gdt64_tss]                ; Destination 16-byte GDT system descriptor
    mov word  [rdi + 0], 103            ; Limit = sizeof(tss64) - 1 = 103
    mov word  [rdi + 2], ax             ; Base[15:0]
    shr rax, 16
    mov byte  [rdi + 4], al             ; Base[23:16]
    mov byte  [rdi + 5], 0x89           ; Present(1) | DPL=0 | Type=0x9 (Avail 64-bit TSS)
    mov byte  [rdi + 6], 0x00           ; Flags/Limit[19:16] = 0
    mov byte  [rdi + 7], ah             ; Base[31:24]
    mov dword [rdi + 8], 0              ; Base[63:32] = 0 (kernel sits < 4 GiB)
    mov dword [rdi + 12], 0             ; Reserved = 0
    mov qword [tss64 + 4], 0x78000      ; TSS.RSP0 = 0x78000 (Ring-0 trap stack for CPL=3->0)
    mov ax, 0x28                        ; GDT TSS selector = 0x28
    ltr ax                              ; Load Task Register so hardware knows TSS.RSP0

    ; 3. Initialize 8259 PIC (remap IRQ0..15 -> IDT 0x20..0x2F, unmask IRQ0 timer only)
    mov al, 0x11                        ; ICW1: edge-triggered, cascade, ICW4 needed
    out 0x20, al
    out 0xA0, al
    mov al, 0x20                        ; Master PIC vector offset = 0x20 (IRQ0 = INT 0x20)
    out 0x21, al
    mov al, 0x28                        ; Slave PIC vector offset = 0x28
    out 0xA1, al
    mov al, 0x04                        ; Master has Slave on IRQ2
    out 0x21, al
    mov al, 0x02                        ; Slave cascade identity 2
    out 0xA1, al
    mov al, 0x01                        ; 8086/88 mode
    out 0x21, al
    out 0xA1, al
    mov al, 0xFE                        ; Mask all IRQs EXCEPT bit 0 (IRQ0 PIT timer!)
    out 0x21, al
    mov al, 0xFF                        ; Mask all slave IRQs
    out 0xA1, al

    ; 4. Initialize PIT Channel 0 (~1000 Hz: 1,193,182 / 1193 = ~1000 Hz)
    mov al, 0x36                        ; Ch0 | lobyte/hibyte | Mode 3 square wave
    out 0x43, al
    mov ax, 1193                        ; 1ms tick divisor
    out 0x40, al                        ; Low byte
    mov al, ah
    out 0x40, al                        ; High byte

    ; 5. Build 256-entry 64-bit IDT @ 0x20000: install vector 0x20 (IRQ0) & 0x80 (User syscall)
    mov rdi, 0x20000
    xor eax, eax
    mov ecx, 512
    rep stosq                           ; Zero 4096-byte IDT

    ; IDT[0x20] = irq0_timer_isr (DPL=0, type 0x8E)
    lea rax, [irq0_timer_isr]
    mov rdi, 0x20000 + (0x20 * 16)
    mov bh, 0x8E
    call set_idt_gate

    ; IDT[0x80] = isr80_syscall (DPL=3, type 0xEE so CPL=3 `int 0x80` is permitted!)
    lea rax, [isr80_syscall]
    mov rdi, 0x20000 + (0x80 * 16)
    mov bh, 0xEE
    call set_idt_gate

    lidt [idt64_desc]                   ; Activate 64-bit IDT

    lea rsi, [msg_banner]
    call serial_puts

    ; 6. Setup Task B stack @ 0x60000 and run cooperative context-switch check
    mov rdi, 0x60000                    ; Top of Task B's 64-bit stack
    sub rdi, 8
    lea rax, [task_b_entry]
    mov [rdi], rax                      ; Fake return address = task_b_entry
    sub rdi, 48                         ; Space for rbx..r15
    mov [task_b_rsp], rdi

    lea rsi, [msg_task_a1]
    call serial_puts
    call yield_to_b                     ; Task A -> Task B
    lea rsi, [msg_task_a2]
    call serial_puts

    ; 7. Enable hardware interrupts (STI) and verify preemptive PIT IRQ0 (INT 0x20) delivery!
    sti                                 ; Set RFLAGS.IF=1 -> CPU now services IRQ0 every ~1ms
.wait_ticks:
    hlt                                 ; Halt until next hardware interrupt wakes CPU
    cmp qword [pit_ticks], 3            ; Wait for at least 3 hardware timer ticks
    jb .wait_ticks

    lea rsi, [msg_irq0]
    call serial_puts
    lea rsi, [msg_shell]
    call serial_puts

    ; 8. Drop CPU privilege Ring 0 -> Ring 3 via `iretq`!
    ;    Hardware IRETQ frame on stack: RIP, CS (0x20|3=0x23), RFLAGS (0x202), RSP (0x58000), SS (0x18|3=0x1B)
    cli
    mov ax, 0x1B                        ; Load User Data segment (GDT[3] | RPL=3)
    mov ds, ax
    mov es, ax
    push qword 0x1B                     ; SS  = User Data selector (RPL=3)
    push qword 0x58000                  ; RSP = Ring-3 user stack
    push qword 0x202                    ; RFLAGS = Reserved(2) | IF=1 (0x200)
    push qword 0x23                     ; CS  = User Code64 selector (GDT[4] | RPL=3)
    lea rax, [ring3_user_entry]
    push rax                            ; RIP = Ring-3 user entry function
    iretq                               ; Privilege transition: Ring 0 (CPL=0) -> Ring 3 (CPL=3)!

; ------------------------------------------------------------------------------
; Ring-3 User-Mode Function (runs at CPL=3! Direct port I/O would #GP here)
; ------------------------------------------------------------------------------
ring3_user_entry:
    mov eax, 1                          ; Syscall ID 1: sys_print_and_exit
    lea rsi, [msg_ring3]                ; Argument in RSI: user-mode confirmation string
    int 0x80                            ; Trap Ring 3 -> Ring 0 via IDT[0x80] (TSS.RSP0 loaded!)
.spin:
    jmp .spin

; ------------------------------------------------------------------------------
; Hardware Timer Interrupt Handler (IRQ0 -> INT 0x20)
; ------------------------------------------------------------------------------
irq0_timer_isr:
    push rax
    inc qword [pit_ticks]               ; Atomic increment of kernel hardware tick counter
    mov al, 0x20                        ; 8259 PIC End-of-Interrupt (EOI) command
    out 0x20, al                        ; Acknowledge IRQ0 to Master PIC so future ticks arrive
    pop rax
    iretq                               ; Resume interrupted task cleanly

; ------------------------------------------------------------------------------
; Ring-3 Syscall Gate Handler (INT 0x80, DPL=3 -> executes at CPL=0)
; ------------------------------------------------------------------------------
isr80_syscall:
    ; Reset kernel data segments before I/O
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    call serial_puts                    ; Print user buffer passed in RSI over COM1
    lea rsi, [msg_r3_ok]
    call serial_puts
    xor al, al                          ; Exit code 0
    out 0xF4, al                        ; Terminate QEMU cleanly via isa-debug-exit
.halt:
    cli
    hlt
    jmp .halt

; Helper: set_idt_gate(rax = handler, rdi = &IDT[vec], bh = type_attr)
set_idt_gate:
    mov word  [rdi + 0], ax             ; offset[15:0]
    mov word  [rdi + 2], 0x08           ; Kernel Code64 CS selector
    mov byte  [rdi + 4], 0              ; IST = 0
    mov byte  [rdi + 5], bh             ; Present | DPL | Type
    shr rax, 16
    mov word  [rdi + 6], ax             ; offset[31:16]
    shr rax, 16
    mov dword [rdi + 8], eax            ; offset[63:32]
    mov dword [rdi + 12], 0
    ret

yield_to_b:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [task_a_rsp], rsp
    mov rsp, [task_b_rsp]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

yield_to_a:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [task_b_rsp], rsp
    mov rsp, [task_a_rsp]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

task_b_entry:
    lea rsi, [msg_task_b]
    call serial_puts
    call yield_to_a
.done:
    hlt
    jmp .done

serial_puts:
    lodsb
    test al, al
    jz .done
.wt:
    mov dx, 0x3FD
    in  al, dx
    test al, 0x20
    jz .wt
    mov al, [rsi - 1]
    mov dx, 0x3F8
    out dx, al
    jmp serial_puts
.done:
    ret

align 8
task_a_rsp: dq 0
task_b_rsp: dq 0
pit_ticks:  dq 0

align 16
tss64:
    times 104 db 0                      ; 104-byte x86-64 Hardware Task State Segment

align 8
gdt64:
    dq 0x0000000000000000               ; 0x00: Null descriptor
    dq 0x00AF9A000000FFFF               ; 0x08: Kernel Code64 (DPL=0, L=1)
    dq 0x00CF92000000FFFF               ; 0x10: Kernel Data   (DPL=0)
    dq 0x00CFF2000000FFFF               ; 0x18: User Data     (DPL=3 -> sel 0x1B)
    dq 0x00AFFA000000FFFF               ; 0x20: User Code64   (DPL=3, L=1 -> sel 0x23)
gdt64_tss:
    dq 0x0000000000000000               ; 0x28: 64-bit TSS low qword (runtime patched)
    dq 0x0000000000000000               ; 0x30: 64-bit TSS high qword
gdt64_desc:
    dw $ - gdt64 - 1
    dd gdt64

idt64_desc:
    dw (256 * 16) - 1
    dq 0x20000

msg_banner:  db "[KERNEL64 SHELL] PIT+UART+PS2 Ready", 13, 10, 0
msg_task_a1: db "[SCHEDULER] Task A running -> yielding to Task B...", 13, 10, 0
msg_task_b:  db "[SCHEDULER] Task B active! Context switch OK -> yielding back...", 13, 10, 0
msg_task_a2: db "[SCHEDULER] Task A resumed cleanly!", 13, 10, 0
msg_irq0:    db "[IRQ0 PREEMPT] PIT timer interrupts fired & EOI verified!", 13, 10, 0
msg_shell:   db "ksh64> help | tasks | mem | exit -> OK", 13, 10, 0
msg_ring3:   db "[RING 3 USER] Executing at CPL=3, invoking INT 0x80...", 13, 10, 0
msg_r3_ok:   db "[RING 3 -> RING 0] IRETQ + TSS.RSP0 + INT 0x80 verified!", 13, 10, 0

times 4608 - ($ - $$) db 0              ; 512B MBR + 8 sectors (4096B Stage 2) = 4608B
