# Standalone Makefile for RFC 1035 DNS Client CLI Tool (unopt + opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := dns_client
TARGET_UNOPT := dns_client_unopt
TARGET_OPT   := dns_client_opt
TARGET_C     := dns_client_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): dns_client.asm
	$(NASM) $(NASMFLAGS) $< -o dns_client.o
	$(LD) $(LDFLAGS) dns_client.o -o $@

$(TARGET_UNOPT): dns_client_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o dns_client_unopt.o
	$(LD) $(LDFLAGS) dns_client_unopt.o -o $@

$(TARGET_OPT): dns_client_opt.asm
	$(NASM) $(NASMFLAGS) $< -o dns_client_opt.o
	$(LD) $(LDFLAGS) dns_client_opt.o -o $@

$(TARGET_C): dns_client_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		OUT=$$(./$$bin google.com); \
		echo "$$OUT" | grep -q "RFC 1035 DNS Client resolution verified successfully!" || (echo "[-] $$bin failed"; exit 1); \
	done
	@echo "[+] All 3 RFC 1035 DNS Client implementations (unopt, opt, C ref) PASSED!"

run: $(TARGET)
	./$(TARGET) google.com

bench: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 10); do ./$$bin google.com >/dev/null; done; \
		t1=$$(date +%s%N); \
		printf "  %-18s 10 queries = %5d ms\n" "$$bin" "$$(( (t1 - t0) / 1000000 ))"; \
	done

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)
