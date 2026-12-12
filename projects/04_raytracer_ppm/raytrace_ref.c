/* Side-by-side C reference for Project 04: 3D Sphere Raytracer (PPM P6) */
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

#define WIDTH     320
#define HEIGHT    320
#define RADIUS_SQ 1440000
#define LIGHT_X   577
#define LIGHT_Y   577

int main(void) {
    static uint8_t file_buf[15 + WIDTH * HEIGHT * 3];
    const char hdr[16] = "P6\n320 320\n255\n";
    for (int i = 0; i < 15; i++) file_buf[i] = (uint8_t)hdr[i];

    uint8_t *p = file_buf + 15;
    for (int y = -160; y < 160; y++) {
        int32_t py = -y * 18;
        int32_t py2 = py * py;
        int32_t ly = py * LIGHT_Y;
        for (int x = -160; x < 160; x++) {
            int32_t px = x * 18;
            int32_t dist_sq = px * px + py2;
            if (dist_sq > RADIUS_SQ) {
                p[0] = 15;
                p[1] = 22;
                p[2] = 36;
            } else {
                int32_t intensity = ((px * LIGHT_X + ly) >> 22) + 60;
                if (intensity < 0) intensity = 0;
                if (intensity > 255) intensity = 255;
                p[0] = (uint8_t)(intensity >> 1);
                p[1] = (uint8_t)intensity;
                p[2] = (uint8_t)intensity;
            }
            p += 3;
        }
    }

    int fd = open("render.ppm", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (fd < 0) return 1;
    ssize_t written = write(fd, file_buf, sizeof(file_buf));
    close(fd);
    (void)written;
    return 0;
}
