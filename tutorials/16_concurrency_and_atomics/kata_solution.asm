; Kata Solution (16_concurrency_and_atomics): Atomic increment counter from 41 to 42 with LOCK XADD
;
; CPU Execution Visual (Atomic Read-Modify-Write via LOCK XADD):
; ┌──────────────────────┐    ┌───────────────────────────────────────────┐    ┌───────────────┐
; │ mov eax, 1           │───>│ lock xadd [rel cnt], eax                  │───>│ mov edi, [cnt]│
; │ EAX = 1              │    │ 1. Cache-line lock (MESI Modified)        │    │ EDI = 42      │
; │ RAX[63:32] = 0       │    │ 2. old = [cnt] (41)                       │    │ RDI[63:32] = 0│
; └──────────────────────┘    │ 3. [cnt] <- 41 + 1 = 42; EAX <- 41        │    └───────┬───────┘
;                             │ 4. Updates RFLAGS (ZF/SF/CF/OF/AF/PF)     │            │
;                             └───────────────────────────────────────────┘            v
;                                                                             sys_exit(42)
section .data                               ; Initialized read/write data segment
cnt: dd 41                                  ; 32-bit shared counter initialized to 41
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    mov eax, 1                              ; EAX = 1 (atomic addend); zero-extends RAX[63:32]
    lock xadd [rel cnt], eax                ; Atomic RMW: [cnt]=41+1=42, EAX=41, RFLAGS updated, full fence
    mov edi, [rel cnt]                      ; Load updated 32-bit counter (42) into EDI; zeros RDI[63:32]
    mov eax, 60                             ; RAX = 60 (sys_exit); zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: sys_exit(42)
