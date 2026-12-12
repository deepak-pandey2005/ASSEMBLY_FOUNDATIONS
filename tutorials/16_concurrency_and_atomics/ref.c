/* Side-by-side C reference for 16_concurrency_and_atomics */
#include <stdatomic.h>
int main(void) { atomic_int c=41; atomic_fetch_add(&c,1); return c; }
