/* Side-by-side C reference for 02_registers_and_memory */
#include <stdint.h>
int main(void) { uint64_t r = 0xFFFFFFFF00000000ULL; r = (uint32_t)42; return (int)r; }
