/* Side-by-side C reference: 4-Level Virtual Address & PTE bitfield decoder */
#include <stdint.h>
#include <stdio.h>

int main(void) {
    uint64_t vaddr = 0x00007FFFFFFFE123ULL;
    printf("VAddr 0x%016llx -> PML4=%llu PDPT=%llu PD=%llu PT=%llu Off=0x%03llx\n",
           (unsigned long long)vaddr,
           (unsigned long long)((vaddr >> 39) & 0x1FF),
           (unsigned long long)((vaddr >> 30) & 0x1FF),
           (unsigned long long)((vaddr >> 21) & 0x1FF),
           (unsigned long long)((vaddr >> 12) & 0x1FF),
           (unsigned long long)(vaddr & 0xFFF));
    return 0;
}
