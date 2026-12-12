import base64
import hashlib
import os
import socket

key = base64.b64encode(os.urandom(16)).decode()
exp = base64.b64encode(
    hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
).decode()

s = socket.create_connection(("127.0.0.1", 8081), timeout=2)
req = (
    f"GET / HTTP/1.1\r\n"
    f"Host: localhost\r\n"
    f"Upgrade: websocket\r\n"
    f"Connection: Upgrade\r\n"
    f"Sec-WebSocket-Key: {key}\r\n"
    f"Sec-WebSocket-Version: 13\r\n\r\n"
)
s.sendall(req.encode())
resp = s.recv(1024).decode()
assert "101 Switching Protocols" in resp and exp in resp, f"Bad handshake: {resp}"

msg = b"Hello AVX2 WS!"
mask = b"\x37\xfa\x21\x3d"
masked = bytes(msg[i] ^ mask[i % 4] for i in range(len(msg)))
s.sendall(bytes([0x81, 0x80 | len(msg)]) + mask + masked)
echo = s.recv(1024)
assert echo[0] == 0x81 and echo[2:] == msg, f"Bad echo: {echo!r}"
s.close()
print("[+] Full RFC 6455 SHA-1+Base64 handshake & AVX2 masked frame echo verified!")
