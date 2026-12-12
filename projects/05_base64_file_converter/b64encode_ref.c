/* Side-by-side C reference for Project 05: Streaming Base64 Encoder */
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

static const char b64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

int main(void) {
    int in_fd = open("input.bin", O_RDONLY);
    if (in_fd < 0) return 1;
    int out_fd = open("output.b64", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (out_fd < 0) { close(in_fd); return 1; }

    static uint8_t in_buf[49152];
    static uint8_t out_buf[65536];
    ssize_t n;

    while ((n = read(in_fd, in_buf, sizeof(in_buf))) > 0) {
        size_t out_len = 0;
        ssize_t i = 0;
        for (; i + 2 < n; i += 3) {
            uint32_t triple = ((uint32_t)in_buf[i] << 16) |
                              ((uint32_t)in_buf[i + 1] << 8) |
                              (uint32_t)in_buf[i + 2];
            out_buf[out_len++] = (uint8_t)b64[(triple >> 18) & 0x3F];
            out_buf[out_len++] = (uint8_t)b64[(triple >> 12) & 0x3F];
            out_buf[out_len++] = (uint8_t)b64[(triple >> 6) & 0x3F];
            out_buf[out_len++] = (uint8_t)b64[triple & 0x3F];
        }
        if (i < n) {
            uint32_t b0 = in_buf[i];
            uint32_t b1 = (i + 1 < n) ? in_buf[i + 1] : 0;
            uint32_t triple = (b0 << 16) | (b1 << 8);
            out_buf[out_len++] = (uint8_t)b64[(triple >> 18) & 0x3F];
            out_buf[out_len++] = (uint8_t)b64[(triple >> 12) & 0x3F];
            out_buf[out_len++] = (i + 1 < n) ? (uint8_t)b64[(triple >> 6) & 0x3F] : '=';
            out_buf[out_len++] = '=';
        }
        ssize_t w = write(out_fd, out_buf, out_len);
        (void)w;
    }

    close(in_fd);
    close(out_fd);
    return 0;
}
