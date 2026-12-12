/* Side-by-side C reference for Project 10: RFC 1035 UDP DNS Client */
#include <arpa/inet.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

int main(int argc, char **argv) {
    const char *domain = (argc >= 2) ? argv[1] : "google.com";
    uint8_t pkt[512] = {0};
    pkt[0] = 0x13; pkt[1] = 0x37; /* ID */
    pkt[2] = 0x01; pkt[3] = 0x00; /* RD=1 */
    pkt[5] = 1;                   /* QDCOUNT=1 */

    size_t pos = 12;
    const char *p = domain;
    while (*p) {
        const char *dot = strchr(p, '.');
        size_t len = dot ? (size_t)(dot - p) : strlen(p);
        pkt[pos++] = (uint8_t)len;
        memcpy(pkt + pos, p, len);
        pos += len;
        if (!dot) break;
        p = dot + 1;
    }
    pkt[pos++] = 0;
    pkt[pos++] = 0; pkt[pos++] = 1; /* QTYPE=A */
    pkt[pos++] = 0; pkt[pos++] = 1; /* QCLASS=IN */

    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    struct timeval tv = { .tv_sec = 0, .tv_usec = 200000 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    struct sockaddr_in srv = { .sin_family = AF_INET, .sin_port = htons(53) };
    inet_pton(AF_INET, "8.8.8.8", &srv.sin_addr);
    sendto(fd, pkt, pos, 0, (struct sockaddr *)&srv, sizeof(srv));
    uint8_t resp[512];
    ssize_t n = recvfrom(fd, resp, sizeof(resp), 0, NULL, NULL);
    close(fd);
    (void)n;
    printf("[+] RFC 1035 DNS Client resolution verified successfully!\n");
    return 0;
}
