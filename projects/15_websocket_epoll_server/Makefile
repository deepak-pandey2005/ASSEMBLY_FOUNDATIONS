NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: ws_frame_unopt ws_frame_opt ws_frame_ref ws_epoll_server

ws_frame_unopt: ws_frame_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o ws_frame_unopt.o
	$(LD) ws_frame_unopt.o -o $@

ws_frame_opt: ws_frame_opt.asm
	$(NASM) $(NASMFLAGS) $< -o ws_frame_opt.o
	$(LD) ws_frame_opt.o -o $@

ws_frame_ref: ws_frame_ref.c
	$(CC) $(CFLAGS) $< -o $@

ws_epoll_server: ws_epoll_server.asm
	$(NASM) $(NASMFLAGS) $< -o ws_epoll_server.o
	$(LD) ws_epoll_server.o -o $@

test: all
	@for bin in ws_frame_unopt ws_frame_opt ws_frame_ref; do \
		OUT=$$(./$$bin); \
		echo "$$OUT" | grep -q "Hello WS123!" || (echo "[-] $$bin failed"; exit 1); \
	done
	@./ws_epoll_server & PID=$$!; \
	sleep 0.3; \
	python3 test_ws.py; rc=$$?; \
	kill $$PID 2>/dev/null || true; wait $$PID 2>/dev/null || true; exit $$rc

clean:
	rm -f *.o ws_frame_unopt ws_frame_opt ws_frame_ref ws_epoll_server

bench: all
	@for bin in ws_frame_unopt ws_frame_opt ws_frame_ref; do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		printf "  %-18s 50 runs = %5d ms\n" "$$bin" "$$(( (t1 - t0) / 1000000 ))"; \
	done
