#!/usr/bin/env bash
# ==============================================================================
# Assembly Foundations - Differential Random-Input Property Test Suite
# Verifies bit-exact equivalence across unopt, opt (AVX2/SHA-NI), C ref, and OS tools
# ==============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== 1. Differential Base64 Fuzzing (10 random lengths, mod 3 & AVX2 boundaries) ==="
make -s -C "$ROOT_DIR/projects/05_base64_file_converter" all
pushd "$ROOT_DIR/projects/05_base64_file_converter" >/dev/null
for sz in 0 1 2 3 23 24 25 47 513 4097; do
    head -c "$sz" /dev/urandom > input.bin
    exp=$(base64 -w 0 input.bin)
    for bin in ./b64encode_unopt ./b64encode_opt ./b64encode_ref; do
        "$bin" >/dev/null
        got=$(cat output.b64)
        [ "$got" = "$exp" ] || { echo "[-] Base64 mismatch at size=$sz for $bin"; exit 1; }
    done
done
rm -f input.bin output.b64
popd >/dev/null
echo "[+] Base64 differential fuzzing (10/10 sizes) PASSED!"

echo "=== 2. Differential SHA-256 Fuzzing (unopt, AVX2+BMI2, SHA-NI QEMU, C, sha256sum) ==="
make -s -C "$ROOT_DIR/projects/06_sha256_hasher" all
pushd "$ROOT_DIR/projects/06_sha256_hasher" >/dev/null
for sz in 0 1 55 56 63 64 65 512 1025 3333; do
    head -c "$sz" /dev/urandom > /tmp/fuzz_sha.bin
    exp=$(sha256sum /tmp/fuzz_sha.bin | awk '{print $1}')
    for bin in "./sha256_unopt" "./sha256_opt" "./sha256_ref" "qemu-x86_64 -cpu max ./sha256_shani"; do
        got=$($bin < /tmp/fuzz_sha.bin | grep "SHA-256:" | awk '{print $3}')
        [ "$got" = "$exp" ] || { echo "[-] SHA-256 mismatch at size=$sz for $bin ($got != $exp)"; exit 1; }
    done
done
rm -f /tmp/fuzz_sha.bin
popd >/dev/null
echo "[+] SHA-256 differential fuzzing (10/10 sizes x 4 engines) PASSED!"

echo "=== 3. Differential JSON Parser Fuzzing (randomized padding & 32B AVX2 boundaries) ==="
make -s -C "$ROOT_DIR/projects/08_json_parser" all
pushd "$ROOT_DIR/projects/08_json_parser" >/dev/null
for pad in 0 1 7 15 31 32 33 63 64 127; do
    ws=$(printf '%*s' "$pad" '')
    doc="{${ws}\"name\":\"FuzzTest\",${ws}\"version\":${pad},\"author\":\"bot\",\"active\":true}"
    for bin in ./asm_json_unopt ./asm_json_opt ./asm_json_ref; do
        out=$(printf '%s' "$doc" | "$bin")
        echo "$out" | grep -q "Found key 'name'    => 'FuzzTest'" || { echo "[-] JSON name fail at pad=$pad"; exit 1; }
        echo "$out" | grep -q "Found key 'version' => ${pad}"    || { echo "[-] JSON version fail at pad=$pad"; exit 1; }
    done
done
popd >/dev/null
echo "[+] JSON Parser differential fuzzing (10/10 alignments) PASSED!"
