NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: uring_srv_unopt uring_srv_opt uring_srv_ref

uring_srv_unopt: uring_srv_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o uring_srv_unopt.o
	$(LD) uring_srv_unopt.o -o $@

uring_srv_opt: uring_srv_opt.asm
	$(NASM) $(NASMFLAGS) $< -o uring_srv_opt.o
	$(LD) uring_srv_opt.o -o $@

uring_srv_ref: uring_srv_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in uring_srv_unopt uring_srv_opt uring_srv_ref; do \
		./$$bin & PID=$$!; \
		sleep 0.3; \
		RESP=$$(echo "hello_uring" | nc -w 1 127.0.0.1 8082 || true); \
		kill $$PID 2>/dev/null || true; wait $$PID 2>/dev/null || true; \
		[ "$$RESP" = "hello_uring" ] || (echo "[-] $$bin echo failed: $$RESP"; exit 1); \
		echo "[+] $$bin TCP echo verified!"; \
	done

clean:
	rm -f *.o uring_srv_unopt uring_srv_opt uring_srv_ref
