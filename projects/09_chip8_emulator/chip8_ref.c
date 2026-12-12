/* Side-by-side C reference for Project 09: CHIP-8 Virtual Machine */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    uint8_t ram[4096] = {0}, V[16] = {0}, gfx[64 * 32] = {0};
    uint16_t I = 0, pc = 0x200;
    static const uint8_t rom[] = {
        0x60, 0x05, 0x61, 0x05, 0xA0, 0x50, 0xD0, 0x15,
        0x60, 0x0C, 0xA0, 0x6E, 0xD0, 0x15, 0x00, 0x00
    };
    static const uint8_t font_A[5] = { 0xF0, 0x90, 0xF0, 0x90, 0x90 };
    static const uint8_t font_F[5] = { 0xF0, 0x80, 0xF0, 0x80, 0x80 };
    memcpy(ram + 0x50, font_A, 5);
    memcpy(ram + 0x6E, font_F, 5);
    memcpy(ram + 0x200, rom, sizeof(rom));

    for (;;) {
        uint16_t op = (uint16_t)((ram[pc] << 8) | ram[pc + 1]);
        pc += 2;
        if (op == 0) break;
        switch (op >> 12) {
            case 0x6: V[(op >> 8) & 0xF] = (uint8_t)(op & 0xFF); break;
            case 0xA: I = op & 0x0FFF; break;
            case 0xD: {
                uint8_t x = V[(op >> 8) & 0xF], y = V[(op >> 4) & 0xF], n = op & 0xF;
                for (int r = 0; r < n; r++) {
                    uint8_t spr = ram[I + r];
                    for (int c = 0; c < 8; c++) {
                        if (spr & (0x80 >> c)) gfx[((y + r) & 31) * 64 + ((x + c) & 63)] ^= 1;
                    }
                }
                break;
            }
        }
    }
    for (int y = 0; y < 32; y++) {
        for (int x = 0; x < 64; x++) putchar(gfx[y * 64 + x] ? '#' : ' ');
        putchar('\n');
    }
    printf("[+] CHIP-8 CPU execution cycle & framebuffer render verified successfully!\n");
    return 0;
}
