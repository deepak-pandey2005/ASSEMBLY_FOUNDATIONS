import concurrent.futures
import socket
import struct


def rotl32(v, c):
    return ((v << c) | (v >> (32 - c))) & 0xFFFFFFFF


def qr(x, a, b, c, d):
    x[a] = (x[a] + x[b]) & 0xFFFFFFFF; x[d] = rotl32(x[d] ^ x[a], 16)
    x[c] = (x[c] + x[d]) & 0xFFFFFFFF; x[b] = rotl32(x[b] ^ x[c], 12)
    x[a] = (x[a] + x[b]) & 0xFFFFFFFF; x[d] = rotl32(x[d] ^ x[a], 8)
    x[c] = (x[c] + x[d]) & 0xFFFFFFFF; x[b] = rotl32(x[b] ^ x[c], 7)


def chacha20_block():
    init = [
        0x61707865, 0x3320646E, 0x79622D32, 0x6B206574,
        0x03020100, 0x07060504, 0x0B0A0908, 0x0F0E0D0C,
        0x13121110, 0x17161514, 0x1B1A1918, 0x1F1E1D1C,
        0x00000001, 0x09000000, 0x4A000000, 0x00000000,
    ]
    x = list(init)
    for _ in range(10):
        qr(x, 0, 4, 8, 12); qr(x, 1, 5, 9, 13); qr(x, 2, 6, 10, 14); qr(x, 3, 7, 11, 15)
        qr(x, 0, 5, 10, 15); qr(x, 1, 6, 11, 12); qr(x, 2, 7, 8, 13); qr(x, 3, 4, 9, 14)
    return b"".join(struct.pack("<I", (x[i] + init[i]) & 0xFFFFFFFF) for i in range(16))


KS = chacha20_block()
MSG = b"Hello Multi-Core ChaCha20!"
EXP = bytes(MSG[i] ^ KS[i] for i in range(len(MSG)))


def one_client(_):
    with socket.create_connection(("127.0.0.1", 8083), timeout=2) as s:
        s.sendall(MSG)
        got = s.recv(64)
        assert got == EXP, f"Mismatch: {got!r} != {EXP!r}"


with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
    list(ex.map(one_client, range(4)))
print("[+] 4 concurrent clients ChaCha20 round-trip verified!")
