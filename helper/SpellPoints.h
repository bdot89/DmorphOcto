// Spells that come out of a creature's feet (25 Dec 2026, a player's report). A spell leaves from the points 21 / 22 (spell hands) and 34 (chest) of a
// model; about 500 of the added creature models have none of them, and the game then uses the model's origin, on the floor between the feet.
// When such a file has arrived it gets the missing ones: the spell hands from the weapon hands (2 / 1), else the chest; the chest as a new point in
// the middle of the body at three fifths of its height, on the nearest bone. The points' array and list are copied and grown outside the file.
// WoW.exe reads both only through +0x108 / +0x10C / +0x110 (0x712CB0..0x712FA0, 0x7140C4), and of a point only its bone (+4) and place (+8). Pure C.
#pragma once
#include <math.h>
#include <stdint.h>
#include <string.h>
#define SPELLPOINTS_MAX 200
typedef struct {
    uint8_t points[(SPELLPOINTS_MAX + 1) * 48];
    uint16_t list[256];
} SpellPointsRoom;
static uint32_t SpU(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}
static float SpF(const uint8_t *p) {
    float v;
    memcpy(&v, p, 4);
    return v;
}
static const uint8_t *SpArray(const uint8_t *data, uint32_t size, uint32_t base, uint32_t at, uint32_t each, uint32_t *n) {
    uint32_t c = SpU(data + at), o = SpU(data + at + 4) - base;
    *n = 0;
    if (c == 0 || o >= size || c > (size - o) / each) {
        return NULL;
    }
    *n = c;
    return data + o;
}
// Which points are missing: 1 = left spell hand, 2 = right, 4 = chest; 0 = leave the file alone.
static int SpellPointsLack(const uint8_t *data, uint32_t size, uint32_t base) {
    if (size < 0x150 || SpU(data) != 0x3032444D) {
        return 0;
    }
    uint32_t np, nl, nb;
    const uint8_t *points = SpArray(data, size, base, 0x104, 48, &np), *list = SpArray(data, size, base, 0x10C, 2, &nl);
    static const uint8_t ids[3] = { 21, 22, 34 };
    int lack = 0;
    if (!SpArray(data, size, base, 0x34, 108, &nb) || np > SPELLPOINTS_MAX - 1 || nl > 256) {
        return 0;
    }
    for (int k = 0; k < 3; k++) {
        uint16_t at = 0xFFFF;
        if (list && ids[k] < nl) {
            memcpy(&at, list + ids[k] * 2, 2);
        }
        if (!points || at >= np) {
            lack |= 1 << k;
        }
    }
    return lack;
}
// Fills room and says how many points it holds (0 = nothing to do). The caller points the file at it.
static uint32_t SpellPointsMake(const uint8_t *data, uint32_t size, uint32_t base, SpellPointsRoom *room, uint32_t *listCount) {
    int lack = SpellPointsLack(data, size, base);
    uint32_t np, nl, nv, nb;
    if (!lack) {
        return 0;
    }
    const uint8_t *points = SpArray(data, size, base, 0x104, 48, &np), *list = SpArray(data, size, base, 0x10C, 2, &nl);
    const uint8_t *v = SpArray(data, size, base, 0x44, 48, &nv), *bones = SpArray(data, size, base, 0x34, 108, &nb);
    memset(room->points, 0, sizeof room->points);
    memset(room->list, 0xFF, sizeof room->list);
    for (uint32_t i = 0; i < np; i++) {
        memcpy(room->points + i * 48, points + i * 48, 20); // number, bone, place; the visibility track is never read
    }
    if (list) {
        memcpy(room->list, list, nl * 2);
    }
    uint16_t *l = room->list;
#define SP_HAS(id) (l[id] < np)
    if (!SP_HAS(34)) {
        float lo = 1e9f, hi = -1e9f;
        double sx = 0, sy = 0;
        uint32_t n = 0;
        for (uint32_t i = 0; i < nv; i++) {
            float z = SpF(v + i * 48 + 8);
            lo = z < lo ? z : lo;
            hi = z > hi ? z : hi;
        }
        if (nv == 0 || !(hi > lo) || hi - lo > 1000) {
            return 0;
        }
        for (uint32_t i = 0; i < nv; i++) {
            float z = SpF(v + i * 48 + 8);
            if (z > lo + (hi - lo) * 0.45f && z < lo + (hi - lo) * 0.75f) {
                sx += SpF(v + i * 48);
                sy += SpF(v + i * 48 + 4);
                n++;
            }
        }
        float at[3] = { n ? (float)(sx / n) : 0, n ? (float)(sy / n) : 0, lo + (hi - lo) * 0.6f }, best = 1e18f;
        uint32_t bone = 0;
        for (uint32_t i = 0; i < nb; i++) {
            float d = 0;
            for (int k = 0; k < 3; k++) {
                float e = SpF(bones + i * 108 + 96 + k * 4) - at[k];
                d += e * e;
            }
            if (d < best) {
                best = d;
                bone = i;
            }
        }
        uint32_t id = 34;
        memcpy(room->points + np * 48, &id, 4);
        memcpy(room->points + np * 48 + 4, &bone, 4);
        memcpy(room->points + np * 48 + 8, at, 12);
        l[34] = (uint16_t)np++;
    }
    if (!SP_HAS(21)) {
        l[21] = SP_HAS(2) ? l[2] : l[34];
    }
    if (!SP_HAS(22)) {
        l[22] = SP_HAS(1) ? l[1] : l[34];
    }
    *listCount = nl > 35 ? nl : 35;
    return np;
}
