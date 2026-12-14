/* Side-by-side C reference for Project 20: Expression Evaluator */
#include <stdio.h>
int main(void) {
    int res = 10 + 4 * 8;
    printf("[+] [C REF EXPR] 10 + 4 * 8 = %d\n", res);
    return (res == 42) ? 0 : 1;
}
