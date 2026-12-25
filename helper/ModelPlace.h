// One model file, placed for every body (25 Dec 2026, user: "fix positions of items and props"). A hat or a pair of wings needs its own size, turn
// and place on each of 46 bodies; as files that is 1.5 GB. Now a look's effect may name a model "<file>~=<28 signs>.mdx": "<file>" is read, and the
// 28 signs (seven numbers of four, base 36: size 0..64, move x y z -16..16, turn x y z -1..1) are laid on it when it has arrived, before the game
// has used it. The same sums as wowport's ExtraWearPack.Orient + ExtraMake.Parts (test_place.c is compared with its files). Pure C.
#pragma once
#include <math.h>
#include <stdint.h>
#include <string.h>
#define PLACE_SIGNS 28
static int PlaceDigit(char c) {
    return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'z' ? (c | 32) - 'a' + 10 : -1;
}
// 1 and the name without the mark (plain may be NULL) and p = size, move, turn (x y z w); 0 when the name has no (whole) mark.
static int PlaceStrip(const char *name, char *plain, size_t size, float p[8]) {
    size_t n = strlen(name);
    if (n >= size || n < PLACE_SIGNS + 3) {
        return 0;
    }
    for (size_t i = 1; i + 2 + PLACE_SIGNS <= n; i++) {
        if (name[i] != '~' || name[i + 1] != '=') {
            continue;
        }
        const char *s = name + i + 2, *end = s + PLACE_SIGNS;
        if (*end != 0 && *end != '.' && *end != '_') {
            return 0;
        }
        double v[7];
        for (int k = 0; k < 7; k++) {
            int t = 0;
            for (int d = 0; d < 4; d++) {
                int g = PlaceDigit(s[k * 4 + d]);
                if (g < 0) {
                    return 0;
                }
                t = t * 36 + g;
            }
            v[k] = t / 1679615.0;
        }
        p[0] = (float)(v[0] * 64);
        for (int k = 0; k < 3; k++) {
            p[1 + k] = (float)(v[1 + k] * 32 - 16);
            p[4 + k] = (float)(v[4 + k] * 2 - 1);
        }
        double w = 1 - (double)p[4] * p[4] - (double)p[5] * p[5] - (double)p[6] * p[6];
        p[7] = (float)(w > 0 ? sqrt(w) : 0);
        if (plain) {
            memcpy(plain, name, i);
            memcpy(plain + i, end, n - i - 2 - PLACE_SIGNS + 1);
        }
        return 1;
    }
    return 0;
}
typedef struct {
    double m[9], s, t[3], q[4];
    uint8_t *data;
    uint32_t size, base; // base = 0: the arrays hold offsets; else they hold addresses, base = the address of data
    uint32_t seen[4096];
    int nseen;
} PlaceJob;
static uint32_t PlaceU(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}
static double PlaceF(const uint8_t *p) {
    float v;
    memcpy(&v, p, 4);
    return v;
}
static void PlacePut(uint8_t *p, double v) {
    float f = (float)v;
    memcpy(p, &f, 4);
}
// The array whose count is at p: its first byte, or NULL when it is empty or not wholly inside the file.
static uint8_t *PlaceArray(const PlaceJob *j, const uint8_t *p, uint32_t each, uint32_t *count) {
    uint32_t n = PlaceU(p), o = PlaceU(p + 4) - j->base;
    *count = 0;
    if (n == 0 || o >= j->size || n > (j->size - o) / each) {
        return NULL;
    }
    *count = n;
    return j->data + o;
}
static void PlaceTurn(const PlaceJob *j, uint8_t *p, double scale, int move) {
    double x = PlaceF(p), y = PlaceF(p + 4), z = PlaceF(p + 8);
    for (int k = 0; k < 3; k++) {
        PlacePut(p + k * 4, scale * (j->m[k * 3] * x + j->m[k * 3 + 1] * y + j->m[k * 3 + 2] * z) + (move ? j->t[k] : 0));
    }
}
static int PlaceFirst(PlaceJob *j, uint32_t at) { // arrays two parts share are changed once
    for (int i = 0; i < j->nseen; i++) {
        if (j->seen[i] == at) {
            return 0;
        }
    }
    if (j->nseen < 4096) {
        j->seen[j->nseen++] = at;
    }
    return 1;
}
static void PlaceGrow(PlaceJob *j, uint8_t *track) { // a 28 byte track of single numbers
    uint32_t n;
    uint8_t *v = PlaceArray(j, track + 20, 4, &n);
    if (v && PlaceFirst(j, (uint32_t)(v - j->data))) {
        for (uint32_t i = 0; i < n; i++) {
            PlacePut(v + i * 4, PlaceF(v + i * 4) * j->s);
        }
    }
}
static void PlaceMul(const double a[4], const double b[4], double r[4]) {
    r[0] = a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1];
    r[1] = a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0];
    r[2] = a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3];
    r[3] = a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2];
}
static void PlaceBox(const PlaceJob *j, uint8_t *p) { // least, most, radius
    double c[3], h[3], rad = 0;
    for (int k = 0; k < 3; k++) {
        double a = PlaceF(p + k * 4), b = PlaceF(p + 12 + k * 4);
        if (!(a <= b) || b - a > 1000) {
            return;
        }
        c[k] = (a + b) / 2;
        h[k] = (b - a) / 2;
    }
    for (int k = 0; k < 3; k++) {
        double mid = j->t[k], half = 0;
        for (int i = 0; i < 3; i++) {
            mid += j->s * j->m[k * 3 + i] * c[i];
            half += j->s * fabs(j->m[k * 3 + i]) * h[i];
        }
        PlacePut(p + k * 4, mid - half);
        PlacePut(p + 12 + k * 4, mid + half);
        double reach = fabs(mid) + half;
        rad += reach * reach;
    }
    PlacePut(p + 24, sqrt(rad));
}
#define PLACE_RIBBON 220
#define PLACE_PARTICLE 504
static void PlaceModel(uint8_t *data, uint32_t size, uint32_t base, const float p[8]) {
    static PlaceJob job;
    PlaceJob *j = &job;
    uint32_t n, m;
    if (size < 0x150) {
        return;
    }
    j->data = data, j->size = size, j->base = base, j->nseen = 0, j->s = p[0];
    double a = p[4], b = p[5], c = p[6], d = p[7];
    double r[9] = { 1 - 2 * (b * b + c * c), 2 * (a * b - c * d), 2 * (a * c + b * d), 2 * (a * b + c * d), 1 - 2 * (a * a + c * c), 2 * (b * c - a * d),
                    2 * (a * c - b * d), 2 * (b * c + a * d), 1 - 2 * (a * a + b * b) };
    memcpy(j->m, r, sizeof r);
    for (int k = 0; k < 3; k++) {
        j->t[k] = p[1 + k];
    }
    double q[4] = { a, b, c, d }, back[4] = { -a, -b, -c, d };
    uint8_t *v = PlaceArray(j, data + 0x44, 48, &n);
    for (uint32_t i = 0; i < n; i++) {
        PlaceTurn(j, v + i * 48, j->s, 1);
        PlaceTurn(j, v + i * 48 + 20, 1, 0);
    }
    v = PlaceArray(j, data + 0x34, 108, &n);
    for (uint32_t i = 0; i < n; i++) {
        uint8_t *bone = v + i * 108;
        PlaceTurn(j, bone + 96, j->s, 1);
        uint8_t *k = PlaceArray(j, bone + 12 + 20, 12, &m);
        if (k && PlaceFirst(j, (uint32_t)(k - data))) {
            for (uint32_t e = 0; e < m; e++) {
                PlaceTurn(j, k + e * 12, j->s, 0);
            }
        }
        k = PlaceArray(j, bone + 40 + 20, 16, &m);
        if (k && PlaceFirst(j, (uint32_t)(k - data))) {
            for (uint32_t e = 0; e < m; e++) {
                double o[4], half[4], whole[4];
                for (int x = 0; x < 4; x++) {
                    o[x] = PlaceF(k + e * 16 + x * 4);
                }
                PlaceMul(q, o, half);
                PlaceMul(half, back, whole);
                for (int x = 0; x < 4; x++) {
                    PlacePut(k + e * 16 + x * 4, whole[x]);
                }
            }
        }
    }
    v = PlaceArray(j, data + 0x104, 48, &n);
    for (uint32_t i = 0; i < n; i++) {
        PlaceTurn(j, v + i * 48 + 8, j->s, 1);
    }
    v = PlaceArray(j, data + 0x134, PLACE_RIBBON, &n);
    for (uint32_t i = 0; i < n; i++) {
        uint8_t *e = v + i * PLACE_RIBBON;
        PlaceTurn(j, e + 8, j->s, 1);
        PlaceGrow(j, e + 92);
        PlaceGrow(j, e + 120);
        PlacePut(e + 156, PlaceF(e + 156) * j->s);
    }
    v = PlaceArray(j, data + 0x13C, PLACE_PARTICLE, &n);
    for (uint32_t i = 0; i < n; i++) {
        static const int grows[5] = { 52, 164, 248, 276, 304 };
        uint8_t *e = v + i * PLACE_PARTICLE;
        PlaceTurn(j, e + 8, j->s, 1);
        for (int k = 0; k < 5; k++) {
            PlaceGrow(j, e + grows[k]);
        }
        for (int k = 0; k < 3; k++) {
            PlacePut(e + 348 + k * 4, PlaceF(e + 348 + k * 4) * j->s);
        }
    }
    v = PlaceArray(j, data + 0x1C, 68, &n);
    for (uint32_t i = 0; i < n; i++) {
        PlaceBox(j, v + i * 68 + 36);
    }
    PlaceBox(j, data + 0xB4);
    PlaceBox(j, data + 0xD0);
}
