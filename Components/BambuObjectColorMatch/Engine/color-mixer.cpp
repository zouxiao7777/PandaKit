// Batch adapter for the MIT-licensed pigment model shipped with Studio 2.9.1.70.
#include "FilamentMixerModel.hpp"
#include <cstdio>

int main() {
    unsigned a, b, c;
    int wa, wb, wc;
    while (std::scanf("%x %d %x %d %x %d", &a,&wa,&b,&wb,&c,&wc) == 6) {
        unsigned char r, g, blue;
        filament_mixer::lerp(a >> 16, a >> 8, a, b >> 16, b >> 8, b,
                             float(wb) / (wa + wb), &r, &g, &blue);
        if (wc > 0)
            filament_mixer::lerp(r, g, blue, c >> 16, c >> 8, c,
                                 float(wc) / (wa + wb + wc), &r, &g, &blue);
        std::printf("#%02X%02X%02X\n", r, g, blue);
    }
    return std::ferror(stdin) ? 1 : 0;
}
