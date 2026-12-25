// gcc -O1 -o test_skillrow test_skillrow.c && ./test_skillrow <the game's SkillRaceClassInfo.dbc>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "SkillRow.h"
static uint32_t *rows, n, w; static int ok, bad;
static void *Find(uint32_t race, uint32_t cls, uint32_t skill) {
    for (uint32_t i = 0; i < n; i++) { uint32_t *r = rows + i * w;
        if (r[1] == skill && (r[2] & (1u << (race - 1))) && (r[3] & (1u << (cls - 1)))) return r; }
    return 0;
}
#define T(c, name) do { if (c) ok++; else { bad++; printf("FAILED %s\n", name); } } while (0)
int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb"); if (!f) return 2;
    uint32_t h[5]; fread(h, 4, 5, f); n = h[1]; w = h[3] / 4; rows = malloc(n * h[3]); fread(rows, h[3], n, f); fclose(f);
    uint32_t *r;
    T(!Find(16, 5, 613), "the crash: Void Elf priest has no Discipline row");
    r = SkillRowFor(Find, 16, 5, 613, 1); T(r && r[1] == 613, "Void Elf priest now gets it");
    T(r == Find(5, 5, 613), "and it is the Undead priest's own row");
    T(SkillRowFor(Find, 5, 5, 613, 0) == Find(5, 5, 613), "own race: unchanged");
    T(SkillRowFor(Find, 5, 5, 164000, 0) == 0, "no such skill, other callers: still nothing, as in the game");
    r = SkillRowFor(Find, 5, 5, 164000, 1); T(r == g_emptySkillRow && !r[4], "no such skill, skill list: empty row");
    T(SkillRowFor(Find, 5, 5, 26, 0) == Find(5, 5, 26), "a known race never borrows");
    // every skill any class can have, for every added race: a row, the same one the first owner race has
    int gaps = 0, seen = 0;
    for (uint32_t i = 0; i < n; i++) for (uint32_t c = 1; c <= 11; c++) if (rows[i * w + 3] & (1u << (c - 1)) && rows[i * w + 2] & 0x7FF)
        for (uint32_t race = 12; race <= 30; race++) { seen++; if (!SkillRowFor(Find, race, c, rows[i * w + 1], 0)) gaps++; }
    T(!gaps && seen > 1000, "all skills, classes and added races");
    printf("%d ok, %d failed (%d lookups for added races)\n", ok, bad, seen);
    return bad != 0;
}
