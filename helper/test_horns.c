// Tests HornRows (DmorphHelper.c, v53) on a HelmetGeosetVisData.dbc: gcc -std=c11 -o t test_horns.c && t <dbc>
// The function is cut out of DmorphHelper.c by the build line below and included with its two addresses redirected:
//   perl -0ne 'print $1 if /(#define HORN_ROWS.*?\n)static int GAME_FASTCALL Script_HideHorns/s' DmorphHelper.c | sed 's/0xC0DC50/\&highestId/;s/0xC0DC4C/\&rowTable/' > horns_cut.h
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int32_t highestId;
static uint32_t **rowTable;
#include "horns_cut.h"
int main(int argc, char **argv) {
    FILE *f = argc > 1 ? fopen(argv[1], "rb") : NULL;
    uint32_t head[5];
    if (!f || fread(head, 4, 5, f) != 5) { puts("no table"); return 1; }
    uint32_t n = head[1], cols = head[2];
    uint32_t *data = malloc(n * cols * 4), *was = malloc(n * cols * 4);
    if (fread(data, cols * 4, n, f) != n) { puts("short"); return 1; }
    memcpy(was, data, n * cols * 4);
    for (uint32_t i = 0; i < n; i++) if ((int32_t)data[i * cols] > highestId) highestId = (int32_t)data[i * cols];
    if (HornRows(1) != -1) { puts("FAIL: no table must say -1"); return 1; }
    rowTable = calloc((size_t)highestId + 1, sizeof *rowTable);
    for (uint32_t i = 0; i < n; i++) rowTable[data[i * cols]] = data + i * cols;
    int fails = 0, human = 0, on = HornRows(1);
    for (uint32_t i = 0; i < n; i++) {
        uint32_t *w = was + i * cols, *d = data + i * cols;
        int h = (w[1] >> 1) & 1;
        human += h;
        for (uint32_t c = 0; c < cols; c++) {
            uint32_t want = w[c] | (h && c == 1 ? 0x8040u : 0) | (h && c == 4 ? 0x8000u : 0);
            if (d[c] != want) fails++;
        }
    }
    if (HornRows(1) != on || on != human) fails++;
    HornRows(0);
    if (memcmp(data, was, n * cols * 4)) { fails++; puts("FAIL: off must put every row back"); }
    HornRows(0);
    HornRows(1); HornRows(0);
    if (memcmp(data, was, n * cols * 4)) fails++;
    // An HD switch while the horns are hidden: the switch must see clean rows, and what it lays there is what comes back.
    HornRows(1); HornsAroundSwitch(0);
    if (memcmp(data, was, n * cols * 4)) { fails++; puts("FAIL: the switch must see clean rows"); }
    for (uint32_t i = 0; i < n; i++) { data[i * cols + 1] ^= 0x104; data[i * cols + 4] ^= 0x22; }
    memcpy(was, data, n * cols * 4);
    HornsAroundSwitch(1);
    for (uint32_t i = 0; i < n; i++) {
        uint32_t *w = was + i * cols, *d = data + i * cols, h = (w[1] >> 1) & 1;
        if (d[1] != (w[1] | (h ? 0x8040u : 0)) || d[4] != (w[4] | (h ? 0x8000u : 0))) fails++;
    }
    HornRows(0);
    if (memcmp(data, was, n * cols * 4)) { fails++; puts("FAIL: the new pack's rows must come back"); }
    HornsAroundSwitch(0); HornsAroundSwitch(1);
    if (memcmp(data, was, n * cols * 4)) { fails++; puts("FAIL: shown horns must stay shown"); }
    printf("%u rows, %d hide a Human's hair, %d changed, fails %d\n", n, human, on, fails);
    return fails != 0;
}
