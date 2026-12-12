/* Side-by-side C reference for Project 01: Interactive Terminal Snake */
#include <stdio.h>
#include <termios.h>
#include <unistd.h>

int main(void) {
    struct termios oldt, newt;
    tcgetattr(0, &oldt);
    newt = oldt;
    newt.c_lflag &= (tcflag_t)~(ICANON | ECHO);
    newt.c_cc[VMIN] = 0;
    newt.c_cc[VTIME] = 0;
    tcsetattr(0, TCSANOW, &newt);

    char c = 0;
    for (int tick = 0; tick < 200; tick++) {
        if (read(0, &c, 1) > 0 && (c == 'q' || c == 'Q')) break;
        usleep(50000);
    }

    tcsetattr(0, TCSANOW, &oldt);
    printf("Snake C reference exited cleanly.\n");
    return 0;
}
