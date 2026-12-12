/* Side-by-side C reference for Module 43: AVX-512 Masked 16-Lane Add */
#include <stdint.h>
#include <stdio.h>

int main(void) {
    int32_t a[16], b[16], out[16];
    uint16_t mask = 0x5555;
    for (int i = 0; i < 16; i++) { a[i] = i + 1; b[i] = 10; }
    for (int i = 0; i < 16; i++) out[i] = (mask & (1u << i)) ? (a[i] + b[i]) : 0;
    printf("[+] [C REF] out[0]=%d out[1]=%d out[14]=%d\n", out[0], out[1], out[14]);
    return 0;
}
