#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <ucontext.h>

#define STACK_SIZE 16384
#define NUM_YIELDS 50000

static ucontext_t ctx_main, ctx_f1, ctx_f2;
static volatile uint64_t accum = 0;
static volatile int f1_done = 0, f2_done = 0;

static void fiber1_fn(void) {
    for (int i = 0; i < NUM_YIELDS; i++) {
        accum += 1;
        swapcontext(&ctx_f1, &ctx_main);
    }
    f1_done = 1;
    swapcontext(&ctx_f1, &ctx_main);
}

static void fiber2_fn(void) {
    for (int i = 0; i < NUM_YIELDS; i++) {
        accum += 2;
        swapcontext(&ctx_f2, &ctx_main);
    }
    f2_done = 1;
    swapcontext(&ctx_f2, &ctx_main);
}

int main(void) {
    char *s1 = malloc(STACK_SIZE);
    char *s2 = malloc(STACK_SIZE);
    if (!s1 || !s2) return 2;

    getcontext(&ctx_f1);
    ctx_f1.uc_stack.ss_sp = s1;
    ctx_f1.uc_stack.ss_size = STACK_SIZE;
    ctx_f1.uc_link = &ctx_main;
    makecontext(&ctx_f1, fiber1_fn, 0);

    getcontext(&ctx_f2);
    ctx_f2.uc_stack.ss_sp = s2;
    ctx_f2.uc_stack.ss_size = STACK_SIZE;
    ctx_f2.uc_link = &ctx_main;
    makecontext(&ctx_f2, fiber2_fn, 0);

    while (!f1_done || !f2_done) {
        if (!f1_done) swapcontext(&ctx_main, &ctx_f1);
        if (!f2_done) swapcontext(&ctx_main, &ctx_f2);
    }

    if (accum != 150000) return 1;
    printf("[+] [FIBER REF C] 100,000 ucontext switches verified! checksum=%lu\n",
           (unsigned long)accum);
    free(s1);
    free(s2);
    return 0;
}
