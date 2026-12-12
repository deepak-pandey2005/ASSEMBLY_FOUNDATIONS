# Standalone Makefile for JSON Lexer & Parser CLI (unopt + AVX2 opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := asm_json
TARGET_UNOPT := asm_json_unopt
TARGET_OPT   := asm_json_opt
TARGET_C     := asm_json_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): json_parser.asm
	$(NASM) $(NASMFLAGS) $< -o json_parser.o
	$(LD) $(LDFLAGS) json_parser.o -o $@

$(TARGET_UNOPT): json_parser_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o json_parser_unopt.o
	$(LD) $(LDFLAGS) json_parser_unopt.o -o $@

$(TARGET_OPT): json_parser_opt.asm
	$(NASM) $(NASMFLAGS) $< -o json_parser_opt.o
	$(LD) $(LDFLAGS) json_parser_opt.o -o $@

$(TARGET_C): json_parser_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@echo "Testing JSON Lexer & Parser (unopt, AVX2 opt, C ref)..."
	@PAYLOAD='{"name":"Assembly Foundations","version":2026,"author":"deepak","active":true}'; \
	for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		OUT=$$(printf "%s" "$$PAYLOAD" | ./$$bin); \
		echo "$$OUT" | grep -q "Found key 'name'    => 'Assembly Foundations'" || (echo "$$bin failed name"; exit 1); \
		echo "$$OUT" | grep -q "Found key 'version' => 2026" || (echo "$$bin failed version"; exit 1); \
		echo "$$OUT" | grep -q "Found key 'author'  => 'deepak'" || (echo "$$bin failed author"; exit 1); \
		echo "$$OUT" | grep -q "Found key 'active'  => true" || (echo "$$bin failed active"; exit 1); \
	done
	@echo "[+] All 3 JSON Parser implementations (unopt, AVX2, C ref) PASSED!"

bench: all
	@python3 -c 'print("{" + ",".join(["\"k%d\":\"v%d\""%(i,i) for i in range(200)]) + ",\"name\":\"Assembly Foundations\",\"version\":2026,\"author\":\"deepak\",\"active\":true}")' > /tmp/json_bench.json
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin < /tmp/json_bench.json >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 50 runs = %5d ms\n" "$$bin" "$$ms"; \
	done
	@rm -f /tmp/json_bench.json

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)
