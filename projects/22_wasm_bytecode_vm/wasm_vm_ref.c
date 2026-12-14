/* Side-by-side C reference for Project 22: WASM Stack VM */
#include <stdint.h>
#include <stdio.h>
int main(void) {
    const uint8_t code[] = { 0x41, 6, 0x41, 7, 0x6C, 0x0B };
    int32_t st[16]; int sp = 0;
    for (size_t ip = 0; code[ip] != 0x0B;) {
        uint8_t op = code[ip++];
        if (op == 0x41) st[sp++] = (int8_t)code[ip++];
        else if (op == 0x6C) { int32_t b = st[--sp]; st[sp-1] *= b; }
    }
    printf("[+] [C REF WASM-VM] result=%d\n", st[0]);
    return (st[0] == 42) ? 0 : 1;
}
