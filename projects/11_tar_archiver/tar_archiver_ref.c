/* Side-by-side C reference for Project 11: POSIX ustar tar Archiver */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static void write_octal(char *dst, size_t width, uint64_t val) {
    for (size_t i = width - 1; i > 0; i--) { dst[i - 1] = (char)('0' + (val & 7)); val >>= 3; }
    dst[width - 1] = 0;
}

int main(int argc, char **argv) {
    if (argc < 3) return 1;
    if (strcmp(argv[1], "create") == 0 && argc >= 4) {
        int out = open(argv[2], O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (out < 0) return 1;
        uint8_t blk[512];
        for (int a = 3; a < argc; a++) {
            struct stat st;
            if (stat(argv[a], &st) < 0) continue;
            memset(blk, 0, 512);
            strncpy((char *)blk, argv[a], 99);
            write_octal((char *)blk + 100, 8, 0644);
            write_octal((char *)blk + 108, 8, 0);
            write_octal((char *)blk + 116, 8, 0);
            write_octal((char *)blk + 124, 12, (uint64_t)st.st_size);
            write_octal((char *)blk + 136, 12, (uint64_t)st.st_mtime);
            memset(blk + 148, ' ', 8);
            blk[156] = '0';
            memcpy(blk + 257, "ustar ", 6);
            unsigned sum = 0;
            for (int i = 0; i < 512; i++) sum += blk[i];
            write_octal((char *)blk + 148, 7, sum);
            blk[155] = ' ';
            ssize_t w = write(out, blk, 512); (void)w;
            int in = open(argv[a], O_RDONLY);
            ssize_t n;
            while ((n = read(in, blk, 512)) > 0) {
                if (n < 512) memset(blk + n, 0, (size_t)(512 - n));
                w = write(out, blk, 512); (void)w;
            }
            close(in);
        }
        memset(blk, 0, 512);
        ssize_t w1 = write(out, blk, 512);
        ssize_t w2 = write(out, blk, 512);
        (void)w1; (void)w2;
        close(out);
        return 0;
    }
    return 0;
}
