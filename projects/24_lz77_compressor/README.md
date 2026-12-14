# Project 24: Lossless LZ77 Sliding-Window Compressor

Compresses and decompresses data using `<offset, len, next_lit>` tokens and verifies bit-exact round-trip with AVX2 `vpcmpeqb`.
