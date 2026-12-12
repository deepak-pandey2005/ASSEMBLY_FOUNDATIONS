/* Side-by-side C reference for Project 07: Memory-Mapped KV Store */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define DB_MAGIC   0x564B4D53u
#define MAX_SLOTS  64

typedef struct {
    uint8_t status;
    char key[31];
    char value[32];
} kv_slot_t;

typedef struct {
    uint32_t magic;
    uint32_t version;
    uint64_t max_slots;
    kv_slot_t slots[MAX_SLOTS];
} mkv_db_t;

int main(int argc, char **argv) {
    if (argc < 2) return 1;
    int fd = open("data.mkv", O_RDWR | O_CREAT, 0644);
    if (fd < 0) return 1;
    if (ftruncate(fd, sizeof(mkv_db_t)) < 0) { close(fd); return 1; }
    mkv_db_t *db = mmap(NULL, sizeof(mkv_db_t), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (db == MAP_FAILED) { close(fd); return 1; }

    if (db->magic != DB_MAGIC) {
        db->magic = DB_MAGIC; db->version = 1; db->max_slots = MAX_SLOTS;
    }

    int rc = 0;
    if (strcmp(argv[1], "set") == 0 && argc >= 4) {
        int free_idx = -1, hit = -1;
        for (int i = 0; i < MAX_SLOTS; i++) {
            if (db->slots[i].status == 1 && strncmp(db->slots[i].key, argv[2], 30) == 0) { hit = i; break; }
            if (db->slots[i].status == 0 && free_idx < 0) free_idx = i;
        }
        int idx = (hit >= 0) ? hit : free_idx;
        if (idx < 0) rc = 1;
        else {
            memset(&db->slots[idx], 0, sizeof(kv_slot_t));
            db->slots[idx].status = 1;
            strncpy(db->slots[idx].key, argv[2], 30);
            strncpy(db->slots[idx].value, argv[3], 31);
            msync(db, sizeof(mkv_db_t), MS_SYNC);
        }
    } else if (strcmp(argv[1], "get") == 0 && argc >= 3) {
        rc = 1;
        for (int i = 0; i < MAX_SLOTS; i++) {
            if (db->slots[i].status == 1 && strncmp(db->slots[i].key, argv[2], 30) == 0) {
                printf("%s\n", db->slots[i].value);
                rc = 0; break;
            }
        }
    } else if (strcmp(argv[1], "dump") == 0) {
        for (int i = 0; i < MAX_SLOTS; i++) {
            if (db->slots[i].status == 1)
                printf("  [Key]: '%s' => '%s'\n", db->slots[i].key, db->slots[i].value);
        }
    } else {
        rc = 1;
    }

    munmap(db, sizeof(mkv_db_t));
    close(fd);
    return rc;
}
