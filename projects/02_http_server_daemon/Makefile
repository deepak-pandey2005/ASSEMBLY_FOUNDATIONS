# Standalone Makefile for Assembly HTTP Server Daemon (unopt + epoll opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := http_server
TARGET_UNOPT := http_server_unopt
TARGET_OPT   := http_server_opt
TARGET_C     := http_server_ref

.PHONY: all run test clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): server_daemon.asm
	$(NASM) $(NASMFLAGS) $< -o server_daemon.o
	$(LD) $(LDFLAGS) server_daemon.o -o $@

$(TARGET_UNOPT): server_daemon_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o server_daemon_unopt.o
	$(LD) $(LDFLAGS) server_daemon_unopt.o -o $@

$(TARGET_OPT): server_daemon_opt.asm
	$(NASM) $(NASMFLAGS) $< -o server_daemon_opt.o
	$(LD) $(LDFLAGS) server_daemon_opt.o -o $@

$(TARGET_C): server_daemon_ref.c
	$(CC) $(CFLAGS) $< -o $@

run: $(TARGET_OPT)
	./$(TARGET_OPT)

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		echo "Testing $$bin endpoints..."; \
		./$$bin & PID=$$!; \
		sleep 0.4; \
		API_RESP=$$(curl -s http://127.0.0.1:8080/api/status || true); \
		HTML_RESP=$$(curl -s http://127.0.0.1:8080/ || true); \
		ERR_RESP=$$(curl -s http://127.0.0.1:8080/nonexistent || true); \
		kill $$PID 2>/dev/null || true; \
		wait $$PID 2>/dev/null || true; \
		echo "$$API_RESP" | grep -q '"status":"online"' || (echo "[-] $$bin /api/status failed"; exit 1); \
		echo "$$HTML_RESP" | grep -q "Assembly Foundations HTTP Server Daemon" || (echo "[-] $$bin / failed"; exit 1); \
		echo "$$ERR_RESP" | grep -q "404 Not Found" || (echo "[-] $$bin 404 failed"; exit 1); \
		echo "[+] $$bin passed all HTTP endpoint checks!"; \
	done

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)
