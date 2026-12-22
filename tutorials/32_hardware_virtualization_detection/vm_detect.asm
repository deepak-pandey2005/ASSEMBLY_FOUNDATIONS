; ==============================================================================
; tutorials/32_hardware_virtualization_detection/vm_detect.asm
; Hardware Virtualization & Hypervisor Detection in Pure x86-64 Assembly.
;
; Detects:
; 1. Whether running inside a Hypervisor / Virtual Machine (CPUID.1:ECX[31])
; 2. Hypervisor Vendor signature string via CPUID leaf 0x40000000 (KVM, Hyper-V, VMware, Xen)
; 3. Bare-metal hardware virtualization capabilities:
;    - Intel VT-x (VMX) support via CPUID.1:ECX[5]
;    - AMD-V (SVM) support via CPUID.0x80000001:ECX[2]

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <cpuid.h>
; #include <unistd.h>
; #include <string.h>
;
; int main(void) {
;     unsigned int eax, ebx, ecx, edx;
;
;     // 1. Query CPUID leaf 1: check hypervisor bit (ECX bit 31)
;     __cpuid(1, eax, ebx, ecx, edx);
;     int is_vm = (ecx & (1U << 31)) != 0;
;
;     if (is_vm) {
;         write(1, "[+] HYPERVISOR DETECTED: System is running inside a Virtual Machine!\n", 69);
;         // 2. Query Hypervisor signature leaf 0x40000000
;         __cpuid(0x40000000, eax, ebx, ecx, edx);
;         char sig[13] = {0};
;         memcpy(sig + 0, &ebx, 4); // "KVMK", "Micr", "VMwa", "XenV"
;         memcpy(sig + 4, &ecx, 4); // "VMKV", "osof", "reVM", "MMXe"
;         memcpy(sig + 8, &edx, 4); // "M",    "t Hv", "ware", "n"
;         // write(1, sig, 12);
;     } else {
;         write(1, "[-] NO HYPERVISOR DETECTED: System is running directly on BARE-METAL hardware.\n", 79);
;     }
;
;     // 3. Query Hardware Virtualization support:
;     // Intel VT-x (VMX): CPUID leaf 1, ECX bit 5
;     int vtx_supported = (ecx & (1U << 5)) != 0;
;
;     // AMD-V (SVM): CPUID extended function 0x80000001, ECX bit 2
;     __cpuid(0x80000000, eax, ebx, ecx, edx);
;     if (eax >= 0x80000001) {
;         __cpuid(0x80000001, eax, ebx, ecx, edx);
;         int svm_supported = (ecx & (1U << 2)) != 0;
;     }
;     _exit(0);
; }
; ==============================================================================
;
; CPU & HYPERVISOR CPUID EXECUTION VISUALIZATION:
;
;   Ring 3 (User Code)                CPU / Hypervisor (VM-Exit on CPUID!)
;   +-----------------------------+   +----------------------------------------+
;   | mov eax, 1                  |   | CPUID is an unconditional VM-Exit trap |
;   | cpuid  (serializes pipeline)|==>| Hypervisor intercepts & sets ECX[31]=1 |
;   | bt ecx, 31  (bit -> RFLAGS.CF)  | Bare-metal CPU keeps ECX[31]=0         |
;   +-----------------------------+   +----------------------------------------+
;          |
;          |-- CF=1 (Hypervisor) --> mov eax, 0x40000000; cpuid
;          |                         EBX[0..3] + ECX[4..7] + EDX[8..11]
;          |                         --> 12B Vendor String ("KVMKVMKVM...", etc.)
;          |
;          +-- Check Bare-Metal / Nested Virtualization Extensions:
;              1. CPUID(EAX=1)          -> bt ecx, 5  -> Intel VT-x (VMX)
;              2. CPUID(EAX=0x80000000) -> EAX >= 0x80000001?
;              3. CPUID(EAX=0x80000001) -> bt ecx, 2  -> AMD-V (SVM)
; ==============================================================================

global _start

%define SYS_WRITE 1                     ; Linux x86-64 syscall #1
%define SYS_EXIT  60                    ; Linux x86-64 syscall #60
%define STDOUT    1                     ; Standard output fd

section .data
    title_banner    db "+================================================+", 10
                    db "|    HARDWARE VIRTUALIZATION & HYPERVISOR DETECT |", 10
                    db "+================================================+", 10
    len_title       equ $ - title_banner

    msg_checking_hv db "[*] Probing CPUID.1:ECX[bit 31] for Hypervisor presence...", 10
    len_checking_hv equ $ - msg_checking_hv

    msg_in_vm       db "[+] HYPERVISOR DETECTED: System is running inside a Virtual Machine!", 10
    len_in_vm       equ $ - msg_in_vm

    msg_bare_metal  db "[-] NO HYPERVISOR DETECTED: System is running directly on BARE-METAL hardware.", 10
    len_bare_metal  equ $ - msg_bare_metal

    msg_sig_prefix  db '[+] Hypervisor Signature String: "', 0
    len_sig_prefix  equ $ - msg_sig_prefix - 1

    msg_sig_suffix  db '"', 10
    len_sig_suffix  equ $ - msg_sig_suffix

    msg_vtx_yes     db "[+] Hardware Virtualization: Intel VT-x (VMX) is SUPPORTED by this CPU.", 10
    len_vtx_yes     equ $ - msg_vtx_yes

    msg_vtx_no      db "[-] Hardware Virtualization: Intel VT-x (VMX) is NOT supported.", 10
    len_vtx_no      equ $ - msg_vtx_no

    msg_svm_yes     db "[+] Hardware Virtualization: AMD-V (SVM) is SUPPORTED by this CPU.", 10
    len_svm_yes     equ $ - msg_svm_yes

    msg_svm_no      db "[-] Hardware Virtualization: AMD-V (SVM) is NOT supported.", 10
    len_svm_no      equ $ - msg_svm_no

    msg_done        db "[+] Virtualization detection diagnostic completed successfully.", 10
    len_done        equ $ - msg_done

section .bss
    hv_sig_buffer   resb 16             ; 12-byte hypervisor signature + null terminator

section .text

_start:
    ; Print Title Banner
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel title_banner]     ; Arg1 (RSI): RIP-relative banner address
    mov     rdx, len_title              ; Arg2 (RDX): length
    syscall

    ; Print checking message
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_checking_hv]  ; Arg1 (RSI): status line
    mov     rdx, len_checking_hv        ; Arg2 (RDX): length
    syscall

    ; --------------------------------------------------------------------------
    ; 1. Check Hypervisor Presence: CPUID EAX = 1
    ;    Note: CPUID is a serializing instruction that writes EAX, EBX, ECX, EDX
    ;    (zero-extending upper 32 bits of RAX..RDX on x86-64).
    ; --------------------------------------------------------------------------
    mov     eax, 1                      ; Select CPUID leaf 1 (Processor Info & Feature Bits)
    cpuid                               ; Execute CPUID (triggers VM-Exit if inside a VM)

    ; Check bit 31 of ECX (Hypervisor Present bit, reserved 0 on bare metal).
    ; `bt ecx, 31` copies bit 31 into RFLAGS.CF without modifying ECX.
    bt      ecx, 31                     ; RFLAGS.CF = ECX[31]
    jc      .hypervisor_found           ; Jump if Carry Flag == 1 (running under hypervisor)

.bare_metal_path:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_bare_metal]   ; Arg1 (RSI): bare-metal message
    mov     rdx, len_bare_metal         ; Arg2 (RDX): length
    syscall
    jmp     .check_hw_extensions        ; Continue to VT-x / AMD-V feature checks

.hypervisor_found:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_in_vm]        ; Arg1 (RSI): VM detected message
    mov     rdx, len_in_vm              ; Arg2 (RDX): length
    syscall

    ; --------------------------------------------------------------------------
    ; 2. Query Hypervisor Signature Leaf: CPUID EAX = 0x40000000
    ; --------------------------------------------------------------------------
    mov     eax, 0x40000000             ; Standard hypervisor CPUID base leaf
    cpuid                               ; Returns max HV leaf in EAX, 12-char vendor in EBX:ECX:EDX

    ; Store 12-byte little-endian ASCII hypervisor signature into hv_sig_buffer:
    ;   EBX = bytes 0..3  (e.g. "KVMK" or "VMwa" or "Micr")
    ;   ECX = bytes 4..7  (e.g. "VMKV" or "reVM" or "osof")
    ;   EDX = bytes 8..11 (e.g. "M\0\0\0" or "ware" or "t Hv")
    lea     rdi, [rel hv_sig_buffer]    ; Destination pointer in .bss
    mov     [rdi + 0], ebx              ; Write 4 bytes from EBX
    mov     [rdi + 4], ecx              ; Write 4 bytes from ECX
    mov     [rdi + 8], edx              ; Write 4 bytes from EDX
    mov     byte [rdi + 12], 0          ; Null terminator for safety

    ; Print Signature Prefix
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_sig_prefix]   ; Arg1 (RSI): prefix
    mov     rdx, len_sig_prefix         ; Arg2 (RDX): length
    syscall

    ; Print 12-byte signature
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel hv_sig_buffer]    ; Arg1 (RSI): 12-byte signature
    mov     rdx, 12                     ; Arg2 (RDX): 12 bytes
    syscall

    ; Print Signature Suffix
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_sig_suffix]   ; Arg1 (RSI): "\"\n"
    mov     rdx, len_sig_suffix         ; Arg2 (RDX): length
    syscall

    ; --------------------------------------------------------------------------
    ; 3. Check Hardware Virtualization Extensions (Intel VT-x & AMD-V)
    ; --------------------------------------------------------------------------
.check_hw_extensions:
    ; Check Intel VT-x (VMX): CPUID EAX = 1 -> ECX[bit 5]
    mov     eax, 1                      ; Select leaf 1
    cpuid                               ; Refresh feature flags in ECX
    bt      ecx, 5                      ; RFLAGS.CF = ECX[5] (VMX support bit)
    jc      .vtx_supported              ; If CF=1, Intel VT-x is supported

    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_vtx_no]       ; Arg1 (RSI): VT-x not supported
    mov     rdx, len_vtx_no             ; Arg2 (RDX): length
    syscall
    jmp     .check_amd_svm

.vtx_supported:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_vtx_yes]      ; Arg1 (RSI): VT-x supported
    mov     rdx, len_vtx_yes            ; Arg2 (RDX): length
    syscall

.check_amd_svm:
    ; Check AMD extended CPUID support: CPUID EAX = 0x80000000
    mov     eax, 0x80000000             ; Query highest supported extended CPUID leaf
    cpuid                               ; EAX = max extended leaf
    cmp     eax, 0x80000001             ; Unsigned compare: is leaf 0x80000001 available?
    jb      .svm_not_supported          ; Jump if Below (CF=1): extended leaf not supported

    ; Check AMD-V (SVM): CPUID EAX = 0x80000001 -> ECX[bit 2]
    mov     eax, 0x80000001             ; Select extended processor feature leaf
    cpuid                               ; ECX[2] = SVM (Secure Virtual Machine) bit
    bt      ecx, 2                      ; RFLAGS.CF = ECX[2]
    jc      .svm_supported              ; If CF=1, AMD-V is supported

.svm_not_supported:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_svm_no]       ; Arg1 (RSI): SVM not supported
    mov     rdx, len_svm_no             ; Arg2 (RDX): length
    syscall
    jmp     .finish

.svm_supported:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_svm_yes]      ; Arg1 (RSI): SVM supported
    mov     rdx, len_svm_yes            ; Arg2 (RDX): length
    syscall

.finish:
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_done]         ; Arg1 (RSI): completion message
    mov     rdx, len_done               ; Arg2 (RDX): length
    syscall

    ; Clean exit
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit
    xor     rdi, rdi                    ; Arg0 (RDI): exit code 0
    syscall
