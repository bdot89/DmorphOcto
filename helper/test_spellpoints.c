// test_spellpoints <list of .m2 files>: SpellPoints.h on real files, prepared the way the game does it (pointers made real). Afterwards every file has
// 21, 22 and 34, old points and their visibility tracks are unchanged key for key, every point shows by WoW.exe's own rule (0x718602: a point
// without keys stays hidden) as it did before, and a second go does nothing. Build 32-bit. (26 Dec 2026: v50 / v51 lost the tracks = no riders.)
#include <stdio.h>
#include <stdlib.h>
#include "SpellPoints.h"
static void Fix(uint8_t *d, uint32_t at) { // count + offset -> count + pointer (0 for an empty one), as 0x71CDF0
    uint32_t c = SpU(d + at), o = SpU(d + at + 4), p = c ? (uint32_t)(uintptr_t)(d + o) : 0;
    memcpy(d + at + 4, &p, 4);
}
static int Shown(const uint8_t *point) { // what the game's flag is on the first frame
    return SpU(point + 0x20) > 0 && *(const uint8_t *)(uintptr_t)SpU(point + 0x2C) != 0;
}
static int SameTrack(const uint8_t *a, const uint8_t *b) {
    static const uint32_t each[3] = { 8, 4, 1 };
    if (memcmp(a, b, 4)) return 0;
    for (int k = 0; k < 3; k++) {
        uint32_t c = SpU(a + 4 + k * 8);
        if (c != SpU(b + 4 + k * 8)) return 0;
        if (c && memcmp((void *)(uintptr_t)SpU(a + 8 + k * 8), (void *)(uintptr_t)SpU(b + 8 + k * 8), c * each[k])) return 0;
    }
    return 1;
}
int main(int argc, char **argv) {
    static SpellPointsRoom room, again;
    char line[600];
    int files = 0, given = 0, bad = 0, low = 0, fresh = 0, lacking = 0, riders = 0, points_ = 0, many = 0;
    uint32_t most = 0;
    FILE *l = fopen(argv[1], "r");
    while (l && fgets(line, sizeof line, l)) {
        line[strcspn(line, "\r\n")] = 0;
        FILE *f = fopen(line, "rb");
        if (!f) { printf("can't open %s\n", line); bad++; continue; }
        fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
        uint8_t *d = calloc(1, n + 64); if (fread(d, 1, n, f) != (size_t)n) bad++; fclose(f);
        files++;
        uint32_t base = (uint32_t)(uintptr_t)d, np = SpU(d + 0x104), oa = SpU(d + 0x108);
        if (np < SPELLPOINTS_MAX && oa < (uint32_t)n) for (uint32_t i = 0; i < np; i++) for (int k = 0; k < 3; k++) Fix(d, oa + i * 48 + 24 + k * 8);
        else { printf("left alone (%u points): %s\n", np, line); }
        Fix(d, 0x34); Fix(d, 0x44); Fix(d, 0x104); Fix(d, 0x10C);
        int lack = SpellPointsLack(d, n, base);
        lacking += lack != 0;
        uint32_t list = 0, points = SpellPointsMake(d, n, base, &room, &list);
        if (points) {
            given++; fresh += points > np;
            for (uint32_t i = 0; i < np; i++) {
                const uint8_t *was = d + oa + i * 48, *is = room.points + i * 48;
                points_++; many += SpU(was + 0x20) > 1;
                if (memcmp(is, was, 20) || !SameTrack(is + 20, was + 20)) { printf("point %u changed: %s\n", i, line); bad++; break; }
                if (Shown(is) != Shown(was)) { printf("point %u shows differently: %s\n", i, line); bad++; break; }
            }
            for (uint32_t i = np; i < points; i++) if (!Shown(room.points + i * 48)) { printf("new point hidden: %s\n", line); bad++; }
            if (room.list[0] < np && Shown(room.points + room.list[0] * 48)) riders++;
            uint32_t to[4] = { points, (uint32_t)(uintptr_t)room.points, list, (uint32_t)(uintptr_t)room.list }; memcpy(d + 0x104, to, 16);
            for (int k = 0; k < 3; k++) { static const uint8_t ids[3] = { 21, 22, 34 }; if (room.list[ids[k]] >= points) { printf("still lacks: %s\n", line); bad++; } }
            if (SpellPointsMake(d, n, base, &again, &list)) { printf("a second go changed it: %s\n", line); bad++; }
            if (points > np) { float *p = (float *)(room.points + np * 48 + 8); if (p[2] < 0.02f) low++; }
            uint32_t u = 0; for (uint32_t i = 0; i < SPELLPOINTS_KEYS; i++) if (room.keys[i]) u = i; if (u > most) most = u;
            memset(room.keys, 0, sizeof room.keys);
        } else if (lack) printf("lacks points but was left alone: %s\n", line);
        free(d);
    }
    printf("%d files, %d lacking, %d given points (%d a new chest point, %d of those under the floor), %d old points checked (%d with many keys), "
        "%d with a rider point that shows, keys used at most %u of %d, %d wrong\n", files, lacking, given, fresh, low, points_, many, riders, most, SPELLPOINTS_KEYS, bad);
    return bad != 0 || files == 0;
}
