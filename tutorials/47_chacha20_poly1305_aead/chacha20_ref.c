/* Side-by-side C reference for Module 47: RFC 8439 ChaCha20 */
#include <stdint.h>
#include <stdio.h>

#define ROTL(a, b) (((a) << (b)) | ((a) >> (32 - (b))))
#define QR(a, b, c, d) (a += b, d ^= a, d = ROTL(d,16), c += d, b ^= c, b = ROTL(b,12), \
                        a += b, d ^= a, d = ROTL(d,8),  c += d, b ^= c, b = ROTL(b,7))

int main(void) {
    uint32_t init[16] = {
        0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
        0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c,
        0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c,
        0x00000001, 0x09000000, 0x4a000000, 0x00000000
    }, x[16];
    for (int i = 0; i < 16; i++) x[i] = init[i];
    for (int i = 0; i < 10; i++) {
        QR(x[0],x[4],x[8],x[12]); QR(x[1],x[5],x[9],x[13]); QR(x[2],x[6],x[10],x[14]); QR(x[3],x[7],x[11],x[15]);
        QR(x[0],x[5],x[10],x[15]); QR(x[1],x[6],x[11],x[12]); QR(x[2],x[7],x[8],x[13]); QR(x[3],x[4],x[9],x[14]);
    }
    uint32_t out0 = x[0] + init[0];
    printf("[+] [C REF ChaCha20] word[0]=0x%08x\n", out0);
    return (out0 == 0xE4E7F110u) ? 0 : 1;
}
