/* Side-by-side C reference for Module 46: Cross-Arch Sum 1..10 */
#include <stdio.h>

int main(void) {
    int sum = 0;
    for (int i = 1; i <= 10; i++) sum += i;
    printf("[+] [C REF] Sum 1..10 = %d\n", sum);
    return (sum == 55) ? 0 : 1;
}
