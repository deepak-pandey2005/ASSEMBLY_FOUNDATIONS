/* Side-by-side C reference for Project 03: 44.1kHz 16-bit Stereo WAV Synth */
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

#define TOTAL_FRAMES   88200
#define TOTAL_PCM_DATA (TOTAL_FRAMES * 4)

int main(void) {
    static uint8_t file_buf[44 + TOTAL_PCM_DATA];
    uint32_t *hdr32 = (uint32_t *)file_buf;
    uint16_t *hdr16 = (uint16_t *)file_buf;
    hdr32[0] = 0x46464952u; hdr32[1] = 36u + TOTAL_PCM_DATA; hdr32[2] = 0x45564157u;
    hdr32[3] = 0x20746D66u; hdr32[4] = 16u;
    hdr16[10] = 1; hdr16[11] = 2;
    hdr32[6] = 44100u; hdr32[7] = 176400u;
    hdr16[16] = 4; hdr16[17] = 16;
    hdr32[9] = 0x61746164u; hdr32[10] = TOTAL_PCM_DATA;

    int16_t *pcm = (int16_t *)(file_buf + 44);
    for (int i = 0; i < TOTAL_FRAMES; i++) {
        int32_t amp = (14000 * (TOTAL_FRAMES - i)) / TOTAL_FRAMES;
        int16_t l = (i % 100 < 50) ? 8000 : -8000;
        int16_t r = (i % 67 < 33) ? 6000 : -6000;
        pcm[i * 2 + 0] = (int16_t)((l * amp) / 14000);
        pcm[i * 2 + 1] = (int16_t)((r * amp) / 14000);
    }

    int fd = open("output.wav", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (fd < 0) return 1;
    ssize_t w = write(fd, file_buf, sizeof(file_buf));
    close(fd);
    (void)w;
    return 0;
}
