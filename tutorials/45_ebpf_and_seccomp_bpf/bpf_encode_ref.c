/* Side-by-side C reference: 64-bit eBPF & Seccomp-BPF instruction structs */
#include <stdint.h>
#include <stdio.h>

struct ebpf_insn { uint8_t code; uint8_t dst_reg:4; uint8_t src_reg:4; int16_t off; int32_t imm; };

int main(void) {
    struct ebpf_insn prog[] = {
        { 0xb7, 0, 0, 0, 20 },
        { 0x07, 0, 0, 0, 22 },
        { 0x95, 0, 0, 0, 0  }
    };
    int64_t r[11] = {0};
    for (size_t pc = 0; pc < 3; pc++) {
        if (prog[pc].code == 0xb7) r[prog[pc].dst_reg] = prog[pc].imm;
        else if (prog[pc].code == 0x07) r[prog[pc].dst_reg] += prog[pc].imm;
        else if (prog[pc].code == 0x95) break;
    }
    printf("[+] [C REF] eBPF R0=%ld\n", (long)r[0]);
    return (r[0] == 42) ? 0 : 1;
}
