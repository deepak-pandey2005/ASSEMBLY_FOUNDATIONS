/* Side-by-side C reference for Project 16: Mini ELF64 Loader */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>

int main(void) {
    static const uint8_t elf[128] = {
        0x7F,'E','L','F', 2,1,1,0, 0,0,0,0,0,0,0,0,
        3,0, 62,0, 1,0,0,0,
        120,0,0,0,0,0,0,0, 64,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
        0,0,0,0, 64,0, 56,0, 1,0, 0,0, 0,0, 0,0,
        1,0,0,0, 7,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
        0,0,0,0,0,0,0,0, 128,0,0,0,0,0,0,0, 128,0,0,0,0,0,0,0,
        0,16,0,0,0,0,0,0,
        0xB8, 42, 0, 0, 0, 0xC3, 0x90, 0x90
    };
    uint8_t *mem = mmap(NULL, 4096, PROT_READ|PROT_WRITE|PROT_EXEC, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
    if (mem == MAP_FAILED) return 1;
    memcpy(mem, elf, sizeof(elf));
    int (*entry)(void) = (int (*)(void))(mem + *(const uint64_t *)(elf + 24));
    int rc = entry();
    printf("[+] [C REF Mini-LD] Loaded ELF64 e_entry -> %d\n", rc);
    return (rc == 42) ? 0 : 1;
}
