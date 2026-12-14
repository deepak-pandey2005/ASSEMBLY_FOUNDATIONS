#!/usr/bin/env bash
# ==============================================================================
# Assembly Foundations - Tutorial Katas & C Reference Verification Runner
# Verifies every tutorial's kata_solution.asm + ref.c compiles and passes!
# ==============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOTAL=0
PASSED=0
FAILED=0

for dir in "$ROOT_DIR"/tutorials/[0-9][0-9]_*/; do
    mod="$(basename "$dir")"
    if [ -f "$dir/kata_solution.asm" ] && [ -f "$dir/kata_test.sh" ]; then
        TOTAL=$((TOTAL + 1))
        if (cd "$dir" && bash kata_test.sh >/dev/null 2>&1); then
            PASSED=$((PASSED + 1))
        else
            echo "[FAIL] Kata failed in $mod"
            FAILED=$((FAILED + 1))
        fi
    fi
done

echo "[+] Katas verified: $PASSED / $TOTAL passed (failed: $FAILED)"
[ "$FAILED" -eq 0 ]
