#!/usr/bin/env bash
set -euo pipefail
nasm -f elf64 -w-implicit-abs-deprecated kata_solution.asm -o kata_solution.o
ld kata_solution.o -o kata_solution
gcc -O3 -Wall -Wextra ref.c -o ref_c
set +e
./kata_solution >/dev/null
rc=$?
set -e
[ "$rc" -eq 42 ] || { echo "Expected rc=42, got $rc"; exit 1; }
./ref_c >/dev/null || true
rm -f kata_solution.o kata_solution ref_c
