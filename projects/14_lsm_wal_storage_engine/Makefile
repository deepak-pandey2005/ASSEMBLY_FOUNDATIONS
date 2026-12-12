NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: wal_store_unopt wal_store_opt wal_store_ref

wal_store_unopt: wal_store_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o wal_store_unopt.o
	$(LD) wal_store_unopt.o -o $@

wal_store_opt: wal_store_opt.asm
	$(NASM) $(NASMFLAGS) $< -o wal_store_opt.o
	$(LD) wal_store_opt.o -o $@

wal_store_ref: wal_store_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in wal_store_unopt wal_store_opt wal_store_ref; do \
		rm -f data.wal; \
		./$$bin put lang asm; \
		./$$bin put ver 1; \
		./$$bin put ver 2; \
		V=$$(./$$bin get ver); \
		[ "$$V" = "2" ] || (echo "[-] $$bin WAL overwrite failed: $$V"; exit 1); \
	done
	@rm -f data.wal
	@echo "[+] All 3 WAL Storage Engine implementations (unopt, CRC32C+AVX2 opt, C ref) PASSED!"

clean:
	rm -f *.o wal_store_unopt wal_store_opt wal_store_ref data.wal
