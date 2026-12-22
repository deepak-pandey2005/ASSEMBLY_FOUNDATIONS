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

echo "=== 4. Differential POSIX TAR Archiver Fuzzing (unopt, opt vs GNU tar) ==="
make -s -C "$ROOT_DIR/projects/11_tar_archiver" all
pushd "$ROOT_DIR/projects/11_tar_archiver" >/dev/null
for sz in 1 511 512 513 1537 4099; do
    head -c "$sz" /dev/urandom > fuzz_a.bin
    cp fuzz_a.bin fuzz_expected.bin
    for bin in ./asm_tar_unopt ./asm_tar_opt ./asm_tar_ref; do
        "$bin" create fuzz_out.tar fuzz_a.bin >/dev/null
        rm -f fuzz_a.bin
        tar -xf fuzz_out.tar
        cmp -s fuzz_a.bin fuzz_expected.bin || { echo "[-] TAR mismatch at size=$sz for $bin"; exit 1; }
        if [ "$bin" != "./asm_tar_ref" ]; then
            rm -f fuzz_a.bin
            "$bin" extract fuzz_out.tar >/dev/null
            cmp -s fuzz_a.bin fuzz_expected.bin || { echo "[-] TAR extract mismatch at size=$sz for $bin"; exit 1; }
        fi
    done
    rm -f fuzz_a.bin fuzz_expected.bin fuzz_out.tar
done
popd >/dev/null
echo "[+] POSIX TAR differential fuzzing (6/6 boundary sizes x 3 engines) PASSED!"

echo "=== 5. Differential Brainfuck JIT vs Interpreter vs C Ref ==="
make -s -C "$ROOT_DIR/projects/12_brainfuck_jit" all
pushd "$ROOT_DIR/projects/12_brainfuck_jit" >/dev/null
for code_ch in 65 66 72 90 97 122; do
    # Build randomized BF loop emitting target ASCII char: 5*a + b
    a=$((code_ch / 5))
    b=$((code_ch % 5))
    prog=$(python3 -c "print('+'*$a + '[>+++++<-]>' + '+'*$b + '.')")
    exp=$(python3 -c "print(chr($code_ch))")
    for bin in ./asm_bfjit_unopt ./asm_bfjit_opt ./asm_bfjit_ref; do
        "$bin" -e "$prog" | grep -q "^${exp}$" || { echo "[-] BF mismatch for code=$code_ch ($exp) on $bin"; exit 1; }
    done
done
popd >/dev/null
echo "[+] Brainfuck JIT differential fuzzing (6/6 dynamic programs x 3 engines) PASSED!"

echo "=== 6. Differential Regex JIT vs Interpreter vs C Ref ==="
make -s -C "$ROOT_DIR/projects/13_regex_jit_compiler" all
pushd "$ROOT_DIR/projects/13_regex_jit_compiler" >/dev/null
for trial in 1 2 3 4 5 6; do
    txt=$(python3 -c "import random; random.seed($trial); print(''.join(random.choices('abcXYZ', k=12)))")
    pat=$(python3 -c "s='$txt'; print(s[:2]+'.'+s[3:6]+'.'+s[7:9])")
    bad="ZZZ999"
    for bin in ./regex_jit_unopt ./regex_jit_opt ./regex_jit_ref; do
        "$bin" "$pat" "$txt" >/dev/null || { echo "[-] Regex positive miss ($pat in $txt) for $bin"; exit 1; }
        if "$bin" "$bad" "$txt" >/dev/null 2>&1; then
            echo "[-] Regex false positive ($bad in $txt) for $bin"; exit 1
        fi
    done
done
popd >/dev/null
echo "[+] Regex JIT differential fuzzing (6/6 random pairs x 3 engines) PASSED!"
