/* Side-by-side C reference for Project 21: ModR/M Decoder */
#include <stdint.h>
#include <stdio.h>
int main(void) {
    uint8_t modrm = 0xF8;
    printf("[+] [C REF ModR/M] 0x%02X -> mod=%u reg=%u rm=%u\n",
           modrm, (modrm >> 6) & 3, (modrm >> 3) & 7, modrm & 7);
    return 0;
}
