; Kata (16_concurrency_and_atomics): Atomic increment counter from 41 to 42 with LOCK XADD
;
; CPU Execution Visual (Multi-Core Cache-Coherent LOCK XADD):
; ┌───────────────────────────────────────────────────────────────────────────┐
; │ Core 0 Execution                    L1 Data Cache (MESI Protocol)         │
; │ ──────────────────                  ─────────────────────────────         │
; │ mov eax, 1            ──> EAX = 1   [cnt] = 41 (Shared/Exclusive)         │
; │ [TODO] lock xadd      ──> acquires cache-line lock (Modified state)       │
; │                           atomically: tmp=[cnt], [cnt]=tmp+EAX, EAX=tmp   │
; │ mov edi, [rel cnt]    ──> loads [cnt] into EDI (zero-extends RDI[63:32])  │
; │ mov eax, 60; syscall  ──> Ring 3 -> Ring 0 sys_exit(EDI)                  │
; └───────────────────────────────────────────────────────────────────────────┘
section .data                               ; Initialized read/write data segment
cnt: dd 41                                  ; 32-bit shared counter initialized to 41
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    mov eax, 1                              ; EAX = 1 (increment delta); zero-extends RAX[63:32]
    ; TODO: lock xadd [rel cnt], eax
    mov edi, [rel cnt]                      ; RIP-relative 32-bit load of cnt into EDI (zeros RDI[63:32])
    mov eax, 60                             ; RAX = 60 (sys_exit); zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: RCX<-RIP, R11<-RFLAGS, RIP<-IA32_LSTAR
