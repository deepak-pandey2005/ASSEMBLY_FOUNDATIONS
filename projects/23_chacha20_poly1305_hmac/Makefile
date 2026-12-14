NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: hmac_sha256_opt hmac_sha256_ref

hmac_sha256_opt: hmac_sha256_opt.asm
	$(NASM) $(NASMFLAGS) $< -o hmac_sha256_opt.o
	$(LD) hmac_sha256_opt.o -o $@

hmac_sha256_ref: hmac_sha256_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./hmac_sha256_opt
	@./hmac_sha256_ref
	@echo "[+] Project 23 (HMAC-SHA256 RFC 4231) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./hmac_sha256_opt ./hmac_sha256_ref 25

clean:
	rm -f *.o hmac_sha256_opt hmac_sha256_ref
