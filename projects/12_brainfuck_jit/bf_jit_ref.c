/* Side-by-side C reference for Project 12: Brainfuck Interpreter/Compiler */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *DEFAULT_BF =
    "++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++.";

int main(int argc, char **argv) {
    static char src_buf[32768];
    const char *src = DEFAULT_BF;
    if (argc >= 3 && strcmp(argv[1], "-e") == 0) {
        src = argv[2];
    } else if (argc >= 2) {
        FILE *f = fopen(argv[1], "rb");
        if (!f) return 1;
        size_t n = fread(src_buf, 1, sizeof(src_buf) - 1, f);
        src_buf[n] = 0;
        fclose(f);
        src = src_buf;
    }

    static unsigned char tape[65536];
    unsigned char *ptr = tape + 32768;
    const char *stack[2048];
    int sp = 0;

    for (const char *ip = src; *ip; ip++) {
        switch (*ip) {
            case '>': ptr++; break;
            case '<': ptr--; break;
            case '+': (*ptr)++; break;
            case '-': (*ptr)--; break;
            case '.': putchar(*ptr); break;
            case '[':
                if (*ptr == 0) {
                    int d = 1;
                    while (d && *++ip) { if (*ip == '[') d++; else if (*ip == ']') d--; }
                } else if (sp < 2048) {
                    stack[sp++] = ip;
                }
                break;
            case ']':
                if (sp > 0) {
                    if (*ptr != 0) ip = stack[sp - 1];
                    else sp--;
                }
                break;
        }
    }
    putchar('\n');
    return 0;
}
