/* Side-by-side C reference for Module 42: AVX2 FMA + AES-128 */
#include <immintrin.h>
#include <stdio.h>

int main(void) {
    float a[8] = {1,2,3,4,5,6,7,8}, b[8] = {2,2,2,2,2,2,2,2}, c[8] = {.5,.5,.5,.5,.5,.5,.5,.5};
    float out[8];
    for (int i = 0; i < 8; i++) out[i] = a[i] * b[i] + c[i];
    printf("[+] [C REF] FMA[0]=%.1f FMA[7]=%.1f\n", out[0], out[7]);
    return 0;
}
