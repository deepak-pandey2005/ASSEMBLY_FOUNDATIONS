#!/usr/bin/env bash
# ==============================================================================
# Assembly Foundations - Benchmark Harness
# Compares *_unopt vs *_opt vs *_ref (gcc -O3) wall-clock latency & speedup
# ==============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

C_BOLD="\033[1m"
C_CYAN="\033[1;36m"
C_GREEN="\033[1;32m"
C_RESET="\033[0m"

echo -e "${C_CYAN}======================================================================${C_RESET}"
echo -e "${C_BOLD}       ASSEMBLY FOUNDATIONS - BENCHMARK SUITE (UNOPT vs OPT vs C)     ${C_RESET}"
echo -e "${C_CYAN}======================================================================${C_RESET}"

bench_cmd() {
    local label="$1"
    local cmd="$2"
    local iters="${3:-5}"
    local start_ns end_ns elapsed_ms
    start_ns=$(date +%s%N)
    for ((i = 0; i < iters; i++)); do
        eval "$cmd" >/dev/null 2>&1 || true
    done
    end_ns=$(date +%s%N)
    elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
    local avg_ms=$(( elapsed_ms / iters ))
    printf "  %-34s total=%6d ms  avg=%5d ms (%d runs)\n" "$label" "$elapsed_ms" "$avg_ms" "$iters"
}

FOUND=0
for proj_dir in "$ROOT_DIR"/projects/*/; do
    [ -d "$proj_dir" ] || continue
    if grep -q "^bench:" "$proj_dir/Makefile" 2>/dev/null; then
        FOUND=$((FOUND + 1))
        echo -e "\n${C_GREEN}[*] Benchmarking $(basename "$proj_dir")...${C_RESET}"
        make -s -C "$proj_dir" bench
    fi
done

if [ "$FOUND" -eq 0 ]; then
    echo "No project-level 'bench:' targets found yet."
fi
