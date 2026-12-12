/* Side-by-side C reference for Project 13: Pattern Matcher */
#include <stdio.h>

static int match_here(const char *pat, const char *txt) {
    if (*pat == 0) return 1;
    if (pat[1] == '*') {
        do { if (match_here(pat + 2, txt)) return 1; } while (*txt && (*txt++ == *pat || *pat == '.'));
        return 0;
    }
    if (*txt && (*pat == '.' || *pat == *txt)) return match_here(pat + 1, txt + 1);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    int ok = match_here(argv[1], argv[2]);
    printf("%s\n", ok ? "[+] [C REF] Pattern MATCHED!" : "[-] [C REF] Pattern did not match.");
    return ok ? 0 : 1;
}
