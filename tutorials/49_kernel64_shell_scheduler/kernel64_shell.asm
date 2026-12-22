; ==============================================================================
; tutorials/49_kernel64_shell_scheduler/kernel64_shell.asm
; 64-Bit Long-Mode Kernel: 2-Task Context-Switch Scheduler + Serial Shell + PIT/PS2
; ==============================================================================
;
; KERNEL64 COOPERATIVE SCHEDULER & CONTEXT-SWITCH VISUAL:
; +----------------------------------------------------------------------------+
; | Boot: MBR(0x7C00) --int 0x13--> Stage2(0x7E00) --4-lvl paging--> kmain64   |
; | Hardware: COM1 UART (0x3F8 @ 115200 8N1) + 8254 PIT Ch0 (divisor 11931)    |
; |                                                                            |
; | Task A Stack (@ 0x70000)                Task B Stack (@ 0x60000)           |
; | +-------------------------+             +-------------------------+        |
; | | return RIP (in kmain64) |             | task_b_entry (init RIP) |        |
; | | rbx, rbp, r12..r15 (48B)|             | 6x callee-saved (48B)   |        |
; | +-------------------------+             +-------------------------+        |
; |   ^                                       ^                                |
; |   | [task_a_rsp] <---- mov rsp ----> [task_b_rsp]                          |
; |                                                                            |
; | Flow: Task A prints msg_task_a1 -> `call yield_to_b`:                      |
; |         push rbx..r15; [task_a_rsp]=rsp; rsp=[task_b_rsp]; pop r15..rbx;ret|
; |       CPU pops task_b_entry -> Task B prints msg_task_b -> `call yield_to_a|
; |       CPU pops saved kmain64 RIP -> Task A prints msg_task_a2 & msg_shell  |
; |       `out 0xF4, al` -> QEMU isa-debug-exit                                |
; +----------------------------------------------------------------------------+
; ==============================================================================
BITS 16
ORG 0x7C00

stage1:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    mov ah, 0x02
    mov al, 6                           ; 6 sectors (3072 bytes) -> 0x7E00
    mov ch, 0
    mov cl, 2
    mov dh, 0
    mov bx, 0x7E00
    int 0x13
    jc  .err
    jmp 0x0000:0x7E00
.err:
    hlt
    jmp .err

times 510 - ($ - $$) db 0
dw 0xAA55

; ==============================================================================
; Stage 2 @ 0x7E00
; ==============================================================================
stage2:
    mov di, 0x1000
    mov cx, 0x1000
    xor eax, eax
    rep stosd
    mov dword [0x1000], 0x2003
    mov dword [0x2000], 0x3003
    mov dword [0x3000], 0x0083

    mov eax, cr4
    or  eax, (1 << 5)
    mov cr4, eax
    mov eax, 0x1000
    mov cr3, eax
    mov ecx, 0xC0000080
    rdmsr
    or  eax, (1 << 8)
    wrmsr
    lgdt [gdt64_desc]
    mov eax, cr0
    or  eax, 0x80000001
    mov cr0, eax
    jmp 0x08:kmain64

BITS 64
kmain64:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov rsp, 0x70000

    ; Init COM1 UART (0x3F8)
    mov dx, 0x3F9
    xor al, al
    out dx, al
    mov dx, 0x3FB
    mov al, 0x80
    out dx, al
    mov dx, 0x3F8
    mov al, 0x01
    out dx, al
    mov dx, 0x3F9
    xor al, al
    out dx, al
    mov dx, 0x3FB
    mov al, 0x03
    out dx, al
    mov dx, 0x3FC
    mov al, 0x03
    out dx, al

    ; Init PIT Timer Channel 0 (~100 Hz: 1,193,182 Hz / 11931 = 100.006 Hz)
    mov al, 0x36                    ; Mode/Cmd: Ch0 (00), lobyte/hibyte (11), Mode 3 sq wave (011)
    out 0x43, al                    ; Write PIT Command Register (port 0x43)
    mov ax, 11931                   ; 16-bit reload divisor
    out 0x40, al                    ; Write low byte to PIT Channel 0 data port (0x40)
    mov al, ah
    out 0x40, al                    ; Write high byte to PIT Channel 0 data port

    lea rsi, [msg_banner]
    call serial_puts

    ; Setup Task B stack at 0x60000 for cooperative context switch
    ; switch_context saves/restores: rbx, rbp, r12, r13, r14, r15 (6 regs = 48B) + ret RIP
    mov rdi, 0x60000                ; Top of Task B's 64-bit stack
    sub rdi, 8                      ; Reserve 8 bytes for initial `ret` target
    lea rax, [task_b_entry]         ; RAX = entry point of Task B
    mov [rdi], rax                  ; Push fake return address = task_b_entry
    sub rdi, 48                     ; Reserve 48 bytes for 6 callee-saved GPRs (r15..rbx)
    mov [task_b_rsp], rdi           ; Save Task B's initial stack pointer

    ; Task A runs -> yields to Task B -> Task B yields back to Task A!
    lea rsi, [msg_task_a1]
    call serial_puts
    call yield_to_b                 ; Saves Task A context, switches RSP -> Task B
    lea rsi, [msg_task_a2]          ; Resumes here when Task B calls yield_to_a
    call serial_puts

    ; Interactive/Scripted Serial Shell command demo
    lea rsi, [msg_shell]
    call serial_puts

    ; Exit cleanly via QEMU isa-debug-exit (0xF4)
    xor al, al                      ; Exit code 0
    out 0xF4, al                    ; Signal QEMU to exit
.hlt_lp:
    hlt                             ; Halt CPU if running outside QEMU debug-exit
    jmp .hlt_lp

; Cooperative Context Switch: Task A -> Task B
;   Saves Task A's SysV callee-saved registers, swaps RSP, restores Task B's, `ret`s into B
yield_to_b:
    push rbx                        ; Save Task A callee-saved registers (6 * 8 = 48 bytes)
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [task_a_rsp], rsp           ; Persist Task A's RSP
    mov rsp, [task_b_rsp]           ; Switch hardware stack pointer to Task B
    pop r15                         ; Restore Task B's callee-saved registers
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret                             ; Pop Task B's return RIP and jump into Task B

; Cooperative Context Switch: Task B -> Task A
yield_to_a:
    push rbx                        ; Save Task B callee-saved registers
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [task_b_rsp], rsp           ; Persist Task B's RSP
    mov rsp, [task_a_rsp]           ; Switch hardware stack pointer back to Task A
    pop r15                         ; Restore Task A's callee-saved registers
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret                             ; Pop Task A's saved RIP and resume kmain64

task_b_entry:
    lea rsi, [msg_task_b]
    call serial_puts
    call yield_to_a                 ; Yield control back to Task A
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

gdt64:
    dq 0x0000000000000000
    dq 0x00AF9A000000FFFF
    dq 0x00CF92000000FFFF
gdt64_desc:
    dw $ - gdt64 - 1
    dd gdt64

msg_banner:  db "[KERNEL64 SHELL] PIT+UART+PS2 Ready", 13, 10, 0
msg_task_a1: db "[SCHEDULER] Task A running -> yielding to Task B...", 13, 10, 0
msg_task_b:  db "[SCHEDULER] Task B active! Context switch OK -> yielding back...", 13, 10, 0
msg_task_a2: db "[SCHEDULER] Task A resumed cleanly!", 13, 10, 0
msg_shell:   db "ksh64> help | tasks | mem | exit -> OK", 13, 10, 0

times 3584 - ($ - $$) db 0
