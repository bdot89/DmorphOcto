// test_spellpoints <list of .m2 files>: SpellPoints.h on real files (base 0): afterwards every one has 21, 22 and 34, old points are unchanged, a second go finds nothing.
#include <stdio.h>
#include <stdlib.h>
#include "SpellPoints.h"
int main(int argc, char **argv) {
    static SpellPointsRoom room;
    char line[600];
    int files = 0, given = 0, bad = 0, low = 0, fresh = 0;
    FILE *l = fopen(argv[1], "r");
    while (l && fgets(line, sizeof line, l)) {
        line[strcspn(line, "\r\n")] = 0;
        FILE *f = fopen(line, "rb");
        if (!f) { printf("can't open %s\n", line); bad++; continue; }
        fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
        uint8_t *d = calloc(1, n + sizeof room + 64); if (fread(d, 1, n, f) != (size_t)n) bad++; fclose(f);
        files++;
        uint32_t list = 0, np = SpU(d + 0x104), oa = SpU(d + 0x108), points = SpellPointsMake(d, n, 0, &room, &list);
        if (points) {
            given++; fresh += points > np;
            for (uint32_t i = 0; i < np && points; i++) if (memcmp(room.points + i * 48, d + oa + i * 48, 20)) { bad++; break; }
            uint32_t at = (n + 15) & ~15u; memcpy(d + at, &room, sizeof room);
            uint32_t to[4] = { points, at, list, at + (uint32_t)sizeof room.points }; memcpy(d + 0x104, to, 16);
            if (SpellPointsLack(d, at + sizeof room, 0)) { printf("still lacks: %s\n", line); bad++; }
            if (points > np) { float *p = (float *)(room.points + np * 48 + 8); if (files % 60 == 0) printf("%-60.60s bone %u at %.2f %.2f %.2f\n", strrchr(line, '/') + 1, SpU(room.points + np * 48 + 4), p[0], p[1], p[2]); if (p[2] < 0.02f) low++; }
        }
        free(d);
    }
    printf("%d files, %d given points (%d a new chest point, %d of those under the floor), %d wrong\n", files, given, fresh, low, bad);
    return bad != 0;
}
