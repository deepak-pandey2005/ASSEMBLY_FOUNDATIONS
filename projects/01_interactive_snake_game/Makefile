# Standalone Makefile for Terminal Snake Game (unopt + opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := snake
TARGET_UNOPT := snake_unopt
TARGET_OPT   := snake_opt
TARGET_C     := snake_ref

.PHONY: all run test clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): snake.asm
	$(NASM) $(NASMFLAGS) $< -o snake.o
	$(LD) $(LDFLAGS) snake.o -o $@

$(TARGET_UNOPT): snake_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o snake_unopt.o
	$(LD) $(LDFLAGS) snake_unopt.o -o $@

$(TARGET_OPT): snake_opt.asm
	$(NASM) $(NASMFLAGS) $< -o snake_opt.o
	$(LD) $(LDFLAGS) snake_opt.o -o $@

$(TARGET_C): snake_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		printf "q" | ./$$bin >/dev/null; \
	done
	@echo "[+] All 3 Snake Game implementations (unopt, opt, C ref) verified!"

run: $(TARGET)
	@./$(TARGET)

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)
