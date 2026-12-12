NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: ws_frame_unopt ws_frame_opt ws_frame_ref

ws_frame_unopt: ws_frame_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o ws_frame_unopt.o
	$(LD) ws_frame_unopt.o -o $@

ws_frame_opt: ws_frame_opt.asm
	$(NASM) $(NASMFLAGS) $< -o ws_frame_opt.o
	$(LD) ws_frame_opt.o -o $@

ws_frame_ref: ws_frame_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in ws_frame_unopt ws_frame_opt ws_frame_ref; do \
		OUT=$$(./$$bin); \
		echo "$$OUT"; \
		echo "$$OUT" | grep -q "Hello WS123!" || (echo "[-] $$bin failed"; exit 1); \
	done
	@echo "[+] All 3 RFC 6455 WebSocket Unmasker implementations (unopt, AVX2 opt, C ref) PASSED!"

clean:
	rm -f *.o ws_frame_unopt ws_frame_opt ws_frame_ref
