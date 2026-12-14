NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: btree_db_opt btree_db_ref

btree_db_opt: btree_db_opt.asm
	$(NASM) $(NASMFLAGS) $< -o btree_db_opt.o
	$(LD) btree_db_opt.o -o $@

btree_db_ref: btree_db_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@rm -f btree.db
	@./btree_db_opt
	@./btree_db_ref
	@rm -f btree.db
	@echo "[+] Project 25 (4KB-Page B-Tree Disk DB) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./btree_db_opt ./btree_db_ref 20
	@rm -f btree.db

clean:
	rm -f *.o btree_db_opt btree_db_ref btree.db
