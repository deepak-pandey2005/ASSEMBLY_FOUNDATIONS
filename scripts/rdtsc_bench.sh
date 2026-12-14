#!/usr/bin/env bash
# ==============================================================================
# High-Resolution RDTSC / Wall-Clock Microbenchmark Runner
# Usage: ./scripts/rdtsc_bench.sh <binary_1> <binary_2> [binary_3] [iters]
# ==============================================================================
set -euo pipefail

if [ $# -lt 2 ]; then
    echo "Usage: $0 <unopt_bin> <opt_bin> [c_ref_bin] [iters]"
    exit 1
fi

ITERS=30
BINS=()
for arg in "$@"; do
    if [[ "$arg" =~ ^[0-9]+$ ]]; then
        ITERS="$arg"
    else
        BINS+=("$arg")
    fi
done

printf "%-36s %10s %12s\n" "BINARY" "ITERS" "AVG (us)"
printf "%-36s %10s %12s\n" "------------------------------------" "----------" "------------"

for bin in "${BINS[@]}"; do
    t0=$(date +%s%N)
    for ((i = 0; i < ITERS; i++)); do
        "$bin" >/dev/null 2>&1 || true
    done
    t1=$(date +%s%N)
    avg_us=$(( (t1 - t0) / ITERS / 1000 ))
    printf "%-36s %10d %12d\n" "$(basename "$bin")" "$ITERS" "$avg_us"
done
