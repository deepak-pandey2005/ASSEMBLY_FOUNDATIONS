/* Side-by-side C reference for Project 19: Dynamic .so Loader */
#include <dlfcn.h>
#include <stdio.h>

int main(void) {
    void *h = dlopen("./libguest.so", RTLD_NOW);
    if (!h) return 1;
    int (*fn)(int, int) = (int (*)(int, int))dlsym(h, "guest_magic_add");
    if (!fn) return 1;
    int r = fn(20, 22);
    printf("[+] [C REF dlopen] guest_magic_add(20, 22) = %d\n", r);
    dlclose(h);
    return (r == 42) ? 0 : 1;
}
