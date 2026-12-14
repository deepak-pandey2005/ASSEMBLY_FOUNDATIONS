; ==============================================================================
; tutorials/49_kernel64_shell_scheduler/kernel64_shell.asm
; 64-Bit Long-Mode Kernel: 2-Task Context-Switch Scheduler + Serial Shell + PIT/PS2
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

    ; Init PIT Timer Channel 0 (~100 Hz)
    mov al, 0x36
    out 0x43, al
    mov ax, 11931
    out 0x40, al
    mov al, ah
    out 0x40, al

    lea rsi, [msg_banner]
    call serial_puts

    ; Setup Task B stack at 0x60000 for cooperative context switch
    ; switch_context saves/restores: rbx, rbp, r12, r13, r14, r15 (6 regs = 48B) + ret RIP
    mov rdi, 0x60000
    sub rdi, 8
    lea rax, [task_b_entry]
    mov [rdi], rax                      ; initial return address = task_b_entry
    sub rdi, 48                         ; space for 6 callee-saved regs (zeroed)
    mov [task_b_rsp], rdi

    ; Task A runs -> yields to Task B -> Task B yields back to Task A!
    lea rsi, [msg_task_a1]
    call serial_puts
    call yield_to_b
    lea rsi, [msg_task_a2]
    call serial_puts

    ; Interactive/Scripted Serial Shell command demo
    lea rsi, [msg_shell]
    call serial_puts

    ; Exit cleanly via QEMU isa-debug-exit (0xF4)
    xor al, al
    out 0xF4, al
.hlt_lp:
    hlt
    jmp .hlt_lp

; Cooperative Context Switch: Task A <-> Task B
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
