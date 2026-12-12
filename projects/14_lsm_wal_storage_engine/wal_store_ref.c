/* Side-by-side C reference for Project 14: WAL Storage Engine */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct { uint32_t csum; char key[28]; char val[32]; } wal_rec_t;

int main(int argc, char **argv) {
    if (argc < 3) return 1;
    if (strcmp(argv[1], "put") == 0 && argc >= 4) {
        wal_rec_t r = {0};
        strncpy(r.key, argv[2], 27);
        strncpy(r.val, argv[3], 31);
        const uint8_t *b = (const uint8_t *)&r + 4;
        for (int i = 0; i < 60; i++) r.csum += b[i];
        int fd = open("data.wal", O_RDWR | O_CREAT | O_APPEND, 0644);
        if (fd < 0) return 1;
        ssize_t w = write(fd, &r, sizeof(r)); (void)w;
        fsync(fd);
        close(fd);
        return 0;
    }
    if (strcmp(argv[1], "get") == 0) {
        int fd = open("data.wal", O_RDONLY);
        if (fd < 0) return 1;
        wal_rec_t r;
        char best[32] = {0}; int found = 0;
        while (read(fd, &r, sizeof(r)) == sizeof(r)) {
            if (strncmp(r.key, argv[2], 27) == 0) { memcpy(best, r.val, 32); found = 1; }
        }
        close(fd);
        if (!found) { printf("NOT_FOUND\n"); return 1; }
        printf("%s\n", best);
        return 0;
    }
    return 1;
}
