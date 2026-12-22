; ==============================================================================
; Program: addressing_modes.asm
; Description: Demonstrates all x86-64 memory addressing modes and LEA instruction
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — x86-64 Memory Addressing & AGU Pipeline:
;
;   ┌───────────────────────────────────────────────────────────────────────────┐
;   │ Memory (.data): array[0..4] = [ 10 | 25 | 45 | 70 | 95 ]  (8 bytes each)  │
;   │                                 ^    ^    ^    ^                          │
;   │ 1. Direct:    [val]             ──> loads 1337 from RIP/abs addr   -> RAX │
;   │ 2. Indirect:  [rbx]             ──> RBX=&array[0], reads *RBX=10   -> RCX │
;   │ 3. Base+Disp: [rbx + 8]         ──> RBX+8B = &array[1], reads 25   -> RDX │
;   │ 4. SIB:       [rbx + rdi*8]     ──> RBX+3*8 = &array[3], reads 70  -> R8  │
;   │ 5. SIB+Disp:  [rbx + rdi*8 - 8] ──> RBX+24-8 = &array[2], reads 45 -> R9  │
;   │ 6. LEA (AGU): lea r10,[rbx+rdi*8]   ──> &array[3] (NO mem read!)   -> R10 │
;   │               lea r11,[rdi+rdi*8+4] ──> 3*9+4=31 in AGU            -> R11 │
;   └───────────────────────────────────────────────────────────────────────────┘
;   Note: MOV [mem] dispatches to AGU -> L1d cache -> Load Buffer -> Reg.
;         LEA [mem] dispatches to AGU -> Reg directly (0 memory traffic, RFLAGS intact).
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <unistd.h>
;
; static int64_t array[5] = {10, 25, 45, 70, 95};
; static int64_t val = 1337;
;
; int main(void) {
;     int64_t rax = val;                      // 1. Direct: 1337
;     int64_t *rbx = array;                   // 2. Register Indirect pointer: &array[0]
;     int64_t rcx = *rbx;                     //    rcx = array[0] = 10
;     int64_t rdx = *(rbx + 1);               // 3. Base + Offset: array[1] = 25
;     size_t  rdi = 3;                        // 4. Index: 3
;     int64_t r8  = array[rdi];               //    r8 = array[3] = 70
;     int64_t r9  = array[rdi - 1];           // 5. Base + (Index*Scale) - Offset: array[2] = 45
;     int64_t *r10 = &array[rdi];             // 6. LEA (Address-of): &array[3]
;     int64_t r11 = rdi * 9 + 4;              //    Fast arithmetic via LEA: 31
;
;     _exit(0);
; }
; ==============================================================================

section .data
    ; C equivalent: static int64_t array[5] = {10, 25, 45, 70, 95};
    array: dq 10, 25, 45, 70, 95

    ; C equivalent: static int64_t val = 1337;
    val:   dq 1337

section .text
global _start

_start:
    ; 1. Direct Addressing: load from an absolute symbol/offset
    ; C equivalent: int64_t rax = val;
    mov rax, [val]              ; Direct mem load: RAX = *(uint64_t*)val = 1337 (L1d read)

    ; 2. Register Indirect: address is stored in a register
    ; C equivalent: int64_t *rbx = &array[0]; int64_t rcx = *rbx;
    lea rbx, [array]            ; AGU computes &array[0] -> RBX (no memory access, RFLAGS intact)
    mov rcx, [rbx]              ; Register indirect load: RCX = *RBX = array[0] = 10

    ; 3. Base + Displacement: offset by a constant byte distance (8 bytes = 1 uint64_t)
    ; C equivalent: int64_t rdx = *(rbx + 1); // array[1]
    mov rdx, [rbx + 8]          ; Base+Disp8 load: RDX = *(RBX + 8) = array[1] = 25

    ; 4. Base + (Index * Scale): standard array indexing
    ;    scale can be 1 (char), 2 (short), 4 (int), or 8 (int64_t)
    ; C equivalent: size_t rdi = 3; int64_t r8 = array[rdi];
    mov rdi, 3                  ; RDI = 3 (64-bit array index; RFLAGS unchanged)
    mov r8, [rbx + rdi*8]       ; SIB load (Scale=8): R8 = *(RBX + RDI*8) = array[3] = 70

    ; 5. Base + (Index * Scale) + Displacement
    ; C equivalent: int64_t r9 = array[rdi - 1]; // array[2]
    mov r9, [rbx + rdi*8 - 8]   ; SIB+Disp8 load: R9 = *(RBX + 24 - 8) = array[2] = 45

    ; 6. LEA (Load Effective Address):
    ;    Computes pointer arithmetic (&array[3]) without fetching memory!
    ; C equivalent: int64_t *r10 = &array[rdi];
    lea r10, [rbx + rdi*8]      ; R10 = RBX + RDI*8 (&array[3]); pure AGU op, 0 cache reads

    ; LEA can also be used for zero-latency 3-operand integer arithmetic:
    ; C equivalent: int64_t r11 = rdi * 9 + 4; // 3 * 9 + 4 = 31
    lea r11, [rdi + rdi*8 + 4]  ; 3-operand math in AGU: R11 = 3 + 3*8 + 4 = 31; RFLAGS unchanged

    ; Clean exit returning 0
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (zeroing idiom: clears RDI, sets ZF=1, breaks dep)
    syscall                     ; Ring-3 -> Ring-0 trap: kernel terminates process with code 0
