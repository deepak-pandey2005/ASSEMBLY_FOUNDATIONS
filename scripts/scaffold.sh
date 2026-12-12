#!/usr/bin/env bash
# ==============================================================================
# Scaffold a New Tutorial Module or Standalone Project
# Usage: ./scripts/scaffold.sh <tutorial|project> <dir_name> <binary_name>
# ==============================================================================
set -euo pipefail

if [ $# -lt 3 ]; then
    echo "Usage: $0 <tutorial|project> <dir_name> <binary_name>"
    exit 1
fi

KIND="$1"
DIR_NAME="$2"
BIN_NAME="$3"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ "$KIND" = "tutorial" ]; then
    BASE="$ROOT_DIR/tutorials/$DIR_NAME"
elif [ "$KIND" = "project" ]; then
    BASE="$ROOT_DIR/projects/$DIR_NAME"
else
    echo "Error: kind must be 'tutorial' or 'project'"
    exit 1
fi

mkdir -p "$BASE"

cat > "$BASE/Makefile" <<EOF
NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

TARGET_UNOPT := ${BIN_NAME}_unopt
TARGET_OPT   := ${BIN_NAME}_opt
TARGET_C     := ${BIN_NAME}_ref

.PHONY: all run test bench clean

all: \$(TARGET_UNOPT) \$(TARGET_OPT) \$(TARGET_C)

\$(TARGET_UNOPT): ${BIN_NAME}_unopt.asm
	\$(NASM) \$(NASMFLAGS) \$< -o ${BIN_NAME}_unopt.o
	\$(LD) ${BIN_NAME}_unopt.o -o \$@

\$(TARGET_OPT): ${BIN_NAME}_opt.asm
	\$(NASM) \$(NASMFLAGS) \$< -o ${BIN_NAME}_opt.o
	\$(LD) ${BIN_NAME}_opt.o -o \$@

\$(TARGET_C): ${BIN_NAME}_ref.c
	\$(CC) \$(CFLAGS) \$< -o \$@

run: \$(TARGET_OPT)
	./\$(TARGET_OPT)

test: all
	@./\$(TARGET_UNOPT)
	@./\$(TARGET_OPT)
	@./\$(TARGET_C)
	@echo "[+] All variants passed!"

clean:
	rm -f *.o \$(TARGET_UNOPT) \$(TARGET_OPT) \$(TARGET_C)
EOF

cat > "$BASE/${BIN_NAME}_unopt.asm" <<'EOF'
; Unoptimized baseline implementation
section .text
global _start
_start:
    mov rax, 60     ; sys_exit
    xor rdi, rdi    ; status = 0
    syscall
EOF

cat > "$BASE/${BIN_NAME}_opt.asm" <<'EOF'
; Optimized implementation (SIMD / reduced syscalls / branchless)
section .text
global _start
_start:
    mov eax, 60     ; 32-bit zero-extended sys_exit (saves 1 REX byte)
    xor edi, edi    ; status = 0 (2 bytes vs 7-byte mov rdi, 0)
    syscall
EOF

cat > "$BASE/${BIN_NAME}_ref.c" <<'EOF'
/* Side-by-side C reference implementation */
#include <stdio.h>

int main(void) {
    return 0;
}
EOF

cat > "$BASE/README.md" <<EOF
# ${DIR_NAME}

## Byte-by-Byte Memory & Data Layout

\`\`\`text
+--------+--------+--------+--------+--------+--------+--------+--------+
| Byte 0 | Byte 1 | Byte 2 | Byte 3 | Byte 4 | Byte 5 | Byte 6 | Byte 7 |
+--------+--------+--------+--------+--------+--------+--------+--------+
\`\`\`

## Variants
- \`${BIN_NAME}_unopt.asm\` — Clear, unoptimized baseline
- \`${BIN_NAME}_opt.asm\` — Optimized (SIMD / branchless / minimal syscalls)
- \`${BIN_NAME}_ref.c\` — Side-by-side C reference (\`gcc -O3\`)
EOF

echo "[+] Scaffolded $KIND at $BASE"
