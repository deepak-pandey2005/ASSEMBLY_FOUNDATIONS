/* Side-by-side C reference for Project 18: Multi-Core ChaCha20 epoll Server */
#define _GNU_SOURCE
#include <netinet/in.h>
#include <stdint.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <unistd.h>

#define ROTL(a, b) (((a) << (b)) | ((a) >> (32 - (b))))
#define QR(a, b, c, d) (a += b, d ^= a, d = ROTL(d,16), c += d, b ^= c, b = ROTL(b,12), \
                        a += b, d ^= a, d = ROTL(d,8),  c += d, b ^= c, b = ROTL(b,7))

static void chacha_xor(uint8_t *buf, size_t len) {
    static const uint32_t init[16] = {
        0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
        0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c,
        0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c,
        0x00000001, 0x09000000, 0x4a000000, 0x00000000
    };
    uint32_t x[16];
    for (int i = 0; i < 16; i++) x[i] = init[i];
    for (int i = 0; i < 10; i++) {
        QR(x[0],x[4],x[8],x[12]); QR(x[1],x[5],x[9],x[13]); QR(x[2],x[6],x[10],x[14]); QR(x[3],x[7],x[11],x[15]);
        QR(x[0],x[5],x[10],x[15]); QR(x[1],x[6],x[11],x[12]); QR(x[2],x[7],x[8],x[13]); QR(x[3],x[4],x[9],x[14]);
    }
    for (int i = 0; i < 16; i++) x[i] += init[i];
    const uint8_t *ks = (const uint8_t *)x;
    for (size_t i = 0; i < len; i++) buf[i] ^= ks[i];
}

int main(void) {
    int sfd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0), opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    setsockopt(sfd, SOL_SOCKET, SO_REUSEPORT, &opt, sizeof(opt));
    struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(8083), .sin_addr.s_addr = INADDR_ANY };
    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) return 1;
    listen(sfd, 128);
    int epfd = epoll_create1(0);
    struct epoll_event ev = { .events = EPOLLIN, .data.fd = sfd }, events[32];
    epoll_ctl(epfd, EPOLL_CTL_ADD, sfd, &ev);
    for (;;) {
        int n = epoll_wait(epfd, events, 32, -1);
        for (int i = 0; i < n; i++) {
            int fd = events[i].data.fd;
            if (fd == sfd) {
                int cfd;
                while ((cfd = accept4(sfd, NULL, NULL, SOCK_NONBLOCK)) >= 0) {
                    ev.events = EPOLLIN; ev.data.fd = cfd;
                    epoll_ctl(epfd, EPOLL_CTL_ADD, cfd, &ev);
                }
            } else {
                uint8_t buf[64];
                ssize_t r = read(fd, buf, sizeof(buf));
                if (r > 0) { chacha_xor(buf, (size_t)r); ssize_t w = write(fd, buf, (size_t)r); (void)w; }
                epoll_ctl(epfd, EPOLL_CTL_DEL, fd, NULL);
                close(fd);
            }
        }
    }
}
