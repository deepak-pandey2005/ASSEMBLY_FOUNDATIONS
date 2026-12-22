# Assembly Foundations — Benchmark & ELF Size Report

_Generated automatically by `scripts/bench_report.sh` on 2026-12-22 18:36 UTC using x86_64._

## 1. Benchmark Comparison (`unopt` vs `opt` vs `gcc -O3 ref`)

| Project | Binary / Engine | Result |
| :--- | :--- | :--- |
| `03_wav_audio_generator` | `synth_unopt` | 20 runs = 351 ms |
| `03_wav_audio_generator` | `synth_opt` | 20 runs = 144 ms |
| `03_wav_audio_generator` | `synth_ref` | 20 runs = 174 ms |
| `04_raytracer_ppm` | `raytrace_unopt` | 20 runs = 145 ms |
| `04_raytracer_ppm` | `raytrace_opt` | 20 runs = 114 ms |
| `04_raytracer_ppm` | `raytrace_ref` | 20 runs = 160 ms |
| `05_base64_file_converter` | `b64encode_unopt` | 10 x 2MB = 461 ms |
| `05_base64_file_converter` | `b64encode_opt` | 10 x 2MB = 175 ms |
| `05_base64_file_converter` | `b64encode_ref` | 10 x 2MB = 262 ms |
| `06_sha256_hasher` | `sha256_unopt` | 50 x 4KB = 149 ms |
| `06_sha256_hasher` | `sha256_opt` | 50 x 4KB = 128 ms |
| `06_sha256_hasher` | `sha256_ref` | 50 x 4KB = 192 ms |
| `07_mmap_key_value_store` | `mkvstore_unopt` | 30 gets = 107 ms |
| `07_mmap_key_value_store` | `mkvstore_opt` | 30 gets = 128 ms |
| `07_mmap_key_value_store` | `mkvstore_ref` | 30 gets = 189 ms |
| `08_json_parser` | `asm_json_unopt` | 50 runs = 139 ms |
| `08_json_parser` | `asm_json_opt` | 50 runs = 110 ms |
| `08_json_parser` | `asm_json_ref` | 50 runs = 195 ms |
| `09_chip8_emulator` | `chip8_unopt` | 50 runs = 168 ms |
| `09_chip8_emulator` | `chip8_opt` | 50 runs = 133 ms |
| `09_chip8_emulator` | `chip8_ref` | 50 runs = 329 ms |
| `10_dns_client` | `dns_client_unopt` | 10 queries = 27 ms |
| `10_dns_client` | `dns_client_opt` | 10 queries = 2091 ms |
| `10_dns_client` | `dns_client_ref` | 10 queries = 2103 ms |
| `11_tar_archiver` | `asm_tar_unopt` | 10 x 256KB = 84 ms |
| `11_tar_archiver` | `asm_tar_opt` | 10 x 256KB = 79 ms |
| `11_tar_archiver` | `asm_tar_ref` | 10 x 256KB = 187 ms |
| `12_brainfuck_jit` | `asm_bfjit_unopt` | 20 runs = 67 ms |
| `12_brainfuck_jit` | `asm_bfjit_opt` | 20 runs = 63 ms |
| `12_brainfuck_jit` | `asm_bfjit_ref` | 20 runs = 89 ms |
| `13_regex_jit_compiler` | `regex_jit_unopt` | 50 runs = 120 ms |
| `13_regex_jit_compiler` | `regex_jit_opt` | 50 runs = 116 ms |
| `13_regex_jit_compiler` | `regex_jit_ref` | 50 runs = 164 ms |
| `14_lsm_wal_storage_engine` | `wal_store_unopt` | 15 fsync puts = 88 ms |
| `14_lsm_wal_storage_engine` | `wal_store_opt` | 15 fsync puts = 75 ms |
| `14_lsm_wal_storage_engine` | `wal_store_ref` | 15 fsync puts = 114 ms |
| `15_websocket_epoll_server` | `ws_frame_unopt` | 50 runs = 137 ms |
| `15_websocket_epoll_server` | `ws_frame_opt` | 50 runs = 109 ms |
| `15_websocket_epoll_server` | `ws_frame_ref` | 50 runs = 170 ms |
| `16_mini_elf_loader` | `mini_ld_unopt` | 50 runs = 132 ms |
| `16_mini_elf_loader` | `mini_ld_opt` | 50 runs = 114 ms |
| `16_mini_elf_loader` | `mini_ld_ref` | 50 runs = 172 ms |
| `20_expr_jit_compiler` | `expr_jit_opt` | 25 runs, avg = 3220 us |
| `20_expr_jit_compiler` | `expr_jit_ref` | 25 runs, avg = 4392 us |
| `21_x86_encoder_disasm` | `x86_codec_opt` | 25 runs, avg = 2854 us |
| `21_x86_encoder_disasm` | `x86_codec_ref` | 25 runs, avg = 4325 us |
| `22_wasm_bytecode_vm` | `wasm_vm_opt` | 25 runs, avg = 2651 us |
| `22_wasm_bytecode_vm` | `wasm_vm_ref` | 25 runs, avg = 4104 us |
| `23_chacha20_poly1305_hmac` | `hmac_sha256_opt` | 25 runs, avg = 2623 us |
| `23_chacha20_poly1305_hmac` | `hmac_sha256_ref` | 25 runs, avg = 4348 us |
| `24_lz77_compressor` | `lz77_opt` | 25 runs, avg = 2330 us |
| `24_lz77_compressor` | `lz77_ref` | 25 runs, avg = 4536 us |
| `25_btree_page_db` | `btree_db_opt` | 20 runs, avg = 5726 us |
| `25_btree_page_db` | `btree_db_ref` | 20 runs, avg = 4537 us |
| `27_avx2_fiber_runtime` | `fiber_rt_opt` | 10 runs, avg = 6186 us |
| `27_avx2_fiber_runtime` | `fiber_rt_ref` | 10 runs, avg = 397722 us |

## 2. Project ELF64 Binary & Section Sizes

| Binary | File (B) | .text (B) | .data (B) | .bss (B) |
| :--- | ---: | ---: | ---: | ---: |
| `projects/03_wav_audio_generator/synth` | 10288 | 325 | 113 | 352812 |
| `projects/03_wav_audio_generator/synth_opt` | 10008 | 323 | 69 | 352848 |
| `projects/03_wav_audio_generator/synth_ref` | 16104 | 2452 | 600 | 352880 |
| `projects/03_wav_audio_generator/synth_unopt` | 10312 | 325 | 113 | 352812 |
| `projects/04_raytracer_ppm/raytrace` | 10520 | 390 | 88 | 307208 |
| `projects/04_raytracer_ppm/raytrace_opt` | 10880 | 486 | 320 | 307264 |
| `projects/04_raytracer_ppm/raytrace_ref` | 16112 | 3304 | 600 | 307248 |
| `projects/04_raytracer_ppm/raytrace_unopt` | 10544 | 390 | 88 | 307208 |
| `projects/05_base64_file_converter/b64encode` | 10536 | 633 | 192 | 7184 |
| `projects/05_base64_file_converter/b64encode_opt` | 11232 | 699 | 480 | 114752 |
| `projects/05_base64_file_converter/b64encode_ref` | 16216 | 2276 | 608 | 114720 |
| `projects/05_base64_file_converter/b64encode_unopt` | 10560 | 633 | 192 | 7184 |
| `projects/06_sha256_hasher/sha256` | 11280 | 710 | 504 | 12648 |
| `projects/06_sha256_hasher/sha256_opt` | 17264 | 7017 | 528 | 131560 |
| `projects/06_sha256_hasher/sha256_ref` | 16232 | 3874 | 608 | 65696 |
| `projects/06_sha256_hasher/sha256_shani` | 11088 | 1171 | 512 | 131304 |
| `projects/06_sha256_hasher/sha256_unopt` | 11296 | 710 | 504 | 12648 |
| `projects/07_mmap_key_value_store/mkvstore` | 12304 | 1013 | 350 | 48 |
| `projects/07_mmap_key_value_store/mkvstore_opt` | 11616 | 924 | 137 | 48 |
| `projects/07_mmap_key_value_store/mkvstore_ref` | 16480 | 2958 | 664 | 8 |
| `projects/07_mmap_key_value_store/mkvstore_unopt` | 12320 | 1013 | 350 | 48 |
| `projects/08_json_parser/asm_json` | 12848 | 1000 | 470 | 4384 |
| `projects/08_json_parser/asm_json_opt` | 12776 | 926 | 512 | 65856 |
| `projects/08_json_parser/asm_json_ref` | 16456 | 3549 | 632 | 65576 |
| `projects/08_json_parser/asm_json_unopt` | 12864 | 1000 | 470 | 4384 |
| `projects/09_chip8_emulator/chip8` | 11960 | 776 | 458 | 6264 |
| `projects/09_chip8_emulator/chip8_opt` | 10608 | 418 | 178 | 8240 |
| `projects/09_chip8_emulator/chip8_ref` | 16176 | 2570 | 608 | 16 |
| `projects/09_chip8_emulator/chip8_unopt` | 11976 | 776 | 458 | 6264 |
| `projects/10_dns_client/dns_client` | 13648 | 1254 | 925 | 1600 |
| `projects/10_dns_client/dns_client_opt` | 10768 | 501 | 256 | 1056 |
| `projects/10_dns_client/dns_client_ref` | 16552 | 2966 | 672 | 8 |
| `projects/10_dns_client/dns_client_unopt` | 13664 | 1254 | 925 | 1600 |
| `projects/11_tar_archiver/asm_tar` | 13904 | 2291 | 900 | 4968 |
| `projects/11_tar_archiver/asm_tar_opt` | 11416 | 1272 | 48 | 66192 |
| `projects/11_tar_archiver/asm_tar_ref` | 16392 | 4002 | 648 | 8 |
| `projects/11_tar_archiver/asm_tar_unopt` | 13920 | 2291 | 900 | 4968 |
| `projects/12_brainfuck_jit/asm_bfjit` | 16392 | 3378 | 0 | 114792 |
| `projects/12_brainfuck_jit/asm_bfjit_opt` | 16408 | 3378 | 0 | 114792 |
| `projects/12_brainfuck_jit/asm_bfjit_ref` | 16344 | 2812 | 624 | 98336 |
| `projects/12_brainfuck_jit/asm_bfjit_unopt` | 10808 | 594 | 0 | 114688 |
| `projects/13_regex_jit_compiler/regex_jit_opt` | 10176 | 361 | 96 | 2048 |
| `projects/13_regex_jit_compiler/regex_jit_ref` | 16008 | 3455 | 584 | 8 |
| `projects/13_regex_jit_compiler/regex_jit_unopt` | 10080 | 201 | 64 | 0 |
| `projects/14_lsm_wal_storage_engine/wal_store_opt` | 10400 | 667 | 20 | 65632 |
| `projects/14_lsm_wal_storage_engine/wal_store_ref` | 16440 | 2607 | 656 | 8 |
| `projects/14_lsm_wal_storage_engine/wal_store_unopt` | 10448 | 498 | 20 | 65604 |
| `projects/15_websocket_epoll_server/ws_epoll_server` | 12128 | 1412 | 302 | 5264 |
| `projects/15_websocket_epoll_server/ws_frame_opt` | 9920 | 171 | 96 | 128 |
| `projects/15_websocket_epoll_server/ws_frame_ref` | 16032 | 1645 | 592 | 8 |
| `projects/15_websocket_epoll_server/ws_frame_unopt` | 9840 | 148 | 61 | 128 |
| `projects/16_mini_elf_loader/guest_pie` | 14144 | 105 | 286 | 0 |
| `projects/16_mini_elf_loader/mini_ld_dyn` | 10584 | 611 | 73 | 164 |
| `projects/16_mini_elf_loader/mini_ld_opt` | 10016 | 231 | 197 | 0 |
| `projects/16_mini_elf_loader/mini_ld_ref` | 16056 | 1801 | 592 | 8 |
| `projects/16_mini_elf_loader/mini_ld_unopt` | 9968 | 205 | 194 | 0 |
| `projects/20_expr_jit_compiler/expr_jit_opt` | 9984 | 208 | 113 | 0 |
| `projects/20_expr_jit_compiler/expr_jit_ref` | 15976 | 1432 | 584 | 8 |
| `projects/21_x86_encoder_disasm/x86_codec_opt` | 9672 | 190 | 79 | 0 |
| `projects/21_x86_encoder_disasm/x86_codec_ref` | 15976 | 1464 | 584 | 8 |
| `projects/22_wasm_bytecode_vm/wasm_vm_opt` | 10008 | 152 | 75 | 260 |
| `projects/22_wasm_bytecode_vm/wasm_vm_ref` | 16032 | 1726 | 592 | 8 |
| `projects/23_chacha20_poly1305_hmac/hmac_sha256_opt` | 11032 | 726 | 416 | 608 |
| `projects/23_chacha20_poly1305_hmac/hmac_sha256_ref` | 15976 | 1462 | 584 | 8 |
| `projects/24_lz77_compressor/lz77_opt` | 10368 | 316 | 135 | 640 |
| `projects/24_lz77_compressor/lz77_ref` | 15976 | 1434 | 584 | 8 |
| `projects/25_btree_page_db/btree_db_opt` | 10568 | 493 | 106 | 20 |
| `projects/25_btree_page_db/btree_db_ref` | 15976 | 1454 | 584 | 8 |
| `projects/27_avx2_fiber_runtime/fiber_rt_opt` | 10960 | 743 | 147 | 248 |
| `projects/27_avx2_fiber_runtime/fiber_rt_ref` | 16496 | 2442 | 624 | 3016 |
