/* Side-by-side C reference for 23_cpu_telemetry_and_benchmarking */
#include <x86intrin.h>
int main(void) { return __rdtsc() != 0 ? 1 : 0; }
