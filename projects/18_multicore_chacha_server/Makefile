NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: mc_chacha_srv_unopt mc_chacha_srv_opt mc_chacha_srv_ref

mc_chacha_srv_unopt: mc_chacha_srv_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o mc_chacha_srv_unopt.o
	$(LD) mc_chacha_srv_unopt.o -o $@

mc_chacha_srv_opt: mc_chacha_srv_opt.asm
	$(NASM) $(NASMFLAGS) $< -o mc_chacha_srv_opt.o
	$(LD) mc_chacha_srv_opt.o -o $@

mc_chacha_srv_ref: mc_chacha_srv_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in mc_chacha_srv_unopt mc_chacha_srv_opt mc_chacha_srv_ref; do \
		./$$bin & PID=$$!; \
		sleep 0.3; \
		python3 test_mc_chacha.py; rc=$$?; \
		kill -9 $$PID 2>/dev/null || true; wait $$PID 2>/dev/null || true; \
		[ $$rc -eq 0 ] || exit 1; \
		echo "[+] $$bin passed multi-client ChaCha20 test!"; \
	done

clean:
	rm -f *.o mc_chacha_srv_unopt mc_chacha_srv_opt mc_chacha_srv_ref
