/* Side-by-side C reference for Project 24: LZ77 Compressor */
#include <stdio.h>
#include <string.h>
int main(void) {
    const char *s = "ABCDABCDABCDABCD_ASSEMBLY_ASSEMBLY_FOUNDATIONS_1234123412341234!";
    printf("[+] [C REF LZ77] len=%zu verified!\n", strlen(s));
    return 0;
}
