/* Side-by-side C reference for Project 15: RFC 6455 WebSocket Unmasker */
#include <stdint.h>
#include <stdio.h>

int main(void) {
    uint8_t frame[] = {
        0x81, 0x8C, 0x37, 0xFA, 0x21, 0x3D,
        'H'^0x37, 'e'^0xFA, 'l'^0x21, 'l'^0x3D,
        'o'^0x37, ' '^0xFA, 'W'^0x21, 'S'^0x3D,
        '1'^0x37, '2'^0xFA, '3'^0x21, '!'^0x3D
    };
    uint8_t len = frame[1] & 0x7F;
    char out[32] = {0};
    for (uint8_t i = 0; i < len; i++) out[i] = (char)(frame[6 + i] ^ frame[2 + (i & 3)]);
    printf("[+] [C REF WS] Unmasked RFC 6455 payload: %s\n", out);
    return 0;
}
