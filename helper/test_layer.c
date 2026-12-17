// Checks AnimLayer.h on a hand-built v256 model: gcc -O2 -Wall -o test_layer.exe helper/test_layer.c
#include <stdio.h>
#include "AnimLayer.h"

static int fails = 0, oks = 0;
static void check(int ok, const char *what) {
    if (ok) {
        oks++;
    } else {
        fails++;
        printf("FAIL %s\n", what);
    }
}
static int near(float a, float b) {
    return fabsf(a - b) < 1e-3f;
}

static uint8_t file[8192];
static uint32_t used = 0x200; // header first
static uint32_t put(const void *p, uint32_t n) {
    uint32_t at = used;
    memcpy(file + at, p, n);
    used += (n + 3) & ~3u;
    return at;
}
static void u32(uint32_t at, uint32_t v) {
    memcpy(file + at, &v, 4);
}
// a track: interp, gs, per-sequence ranges, times, values
static void track(uint8_t *tr, uint16_t interp, int16_t gs, const uint32_t *ranges, uint32_t nr, const uint32_t *times,
                  uint32_t nt, const float *vals, uint32_t nvf) {
    memcpy(tr, &interp, 2);
    memcpy(tr + 2, &gs, 2);
    uint32_t r = nr ? put(ranges, nr * 8) : 0, t = put(times, nt * 4), v = put(vals, nvf * 4);
    memcpy(tr + 4, &nr, 4);
    memcpy(tr + 8, &r, 4);
    memcpy(tr + 12, &nt, 4);
    memcpy(tr + 16, &t, 4);
    memcpy(tr + 20, &nt, 4);
    memcpy(tr + 24, &v, 4);
}

int main(void) {
    // sequences: 0 = Stand (0-1000), 1 = an alias of Wave (flag 0x40), 2 = Wave (2000-3000)
    uint8_t seqs[3][AL_SEQ_SIZE] = { { 0 } };
    uint16_t id0 = 0, id67 = 67;
    uint32_t st[3] = { 0, 0, 2000 }, en[3] = { 1000, 0, 3000 }, fl[3] = { 0x20, 0x40, 0x20 };
    for (int i = 0; i < 3; i++) {
        memcpy(seqs[i], i ? &id67 : &id0, 2);
        memcpy(seqs[i] + 4, &st[i], 4);
        memcpy(seqs[i] + 8, &en[i], 4);
        memcpy(seqs[i] + 16, &fl[i], 4);
    }
    // bones: 0 root, 1 shoulder (key bone 3, pivot 0,0,1, parent 0), 2 hand (parent 1, pivot 1,0,1), 3 hip (parent 0)
    uint8_t bones[4][AL_BONE_SIZE] = { { 0 } };
    int32_t keys[4] = { 0, 3, -1, -1 };
    int16_t par[4] = { -1, 0, 1, 0 };
    float piv[4][3] = { { 0, 0, 0 }, { 0, 0, 1 }, { 1, 0, 1 }, { 0, 0, 0.5f } };
    for (int b = 0; b < 4; b++) {
        memcpy(bones[b], &keys[b], 4);
        memcpy(bones[b] + 8, &par[b], 2);
        memcpy(bones[b] + 96, piv[b], 12);
    }
    // shoulder rotation: Wave keys 2000 = none, 3000 = 90 deg about z; Stand has one key (none)
    float h = sqrtf(0.5f);
    uint32_t ranges[3 * 2] = { 0, 0, 0, 0, 1, 2 }, times[3] = { 0, 2000, 3000 };
    float quats[3 * 4] = { 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, h, h };
    track(bones[1] + 40, 1, -1, ranges, 3, times, 3, quats, 12);
    // hand: translation on a global sequence (loop 400 ms), Hermite (value, in, out per key)
    uint32_t gtimes[2] = { 0, 400 };
    float gvals[2 * 9] = { 0, 0, 0, 9, 9, 9, 9, 9, 9, 0, 0, 2, 9, 9, 9, 9, 9, 9 };
    track(bones[2] + 12, 2, 0, NULL, 0, gtimes, 2, gvals, 18);
    uint32_t loops[1] = { 400 };
    uint16_t look[27];
    for (int i = 0; i < 27; i++) {
        look[i] = 0xFFFF;
    }
    look[3] = 1;
    uint32_t aseq = put(seqs, sizeof seqs), abone = put(bones, sizeof bones), aloop = put(loops, 4), alook = put(look, 54);
    u32(0x14, 1);
    u32(0x18, aloop);
    u32(0x1C, 3);
    u32(0x20, aseq);
    u32(0x34, 4);
    u32(0x38, abone);
    u32(0x3C, 27);
    u32(0x40, alook);
    const uint8_t *data = file;

    uint32_t s = 0, e = 0;
    check(AL_FindSequence(data, 67, &s, &e) == 2 && s == 2000 && e == 3000, "finds Wave, skipping its alias");
    check(AL_FindSequence(data, 69, &s, &e) == -1, "a missing animation is -1");
    check(AL_KeyBone(data, 3) == 1, "key bone 3 through the lookup");
    check(AL_KeyBone(data, 0) == 0, "key bone 0 through the bones' own field (lookup says none)");
    uint16_t set[8];
    int n = AL_BoneSet(data, 1, set, 8);
    check(n == 2 && set[0] == 1 && set[1] == 2, "the set is the shoulder and what hangs off it, not the hip");

    float q[4];
    const uint8_t *b1 = data + abone + AL_BONE_SIZE;
    check(AL_Track(data, b1 + 40, 4, 2, 2000, 500, loops, 1, q) && near(q[2], sinf(0.3927f)) && near(q[3], cosf(0.3927f)),
          "halfway through Wave: 45 deg");
    check(AL_Track(data, b1 + 40, 4, 2, 2000, 5000, loops, 1, q) && near(q[2], h), "past the end holds the last key");
    float t[3];
    const uint8_t *b2 = data + abone + 2 * AL_BONE_SIZE;
    check(AL_Track(data, b2 + 12, 3, 2, 2000, 300, loops, 1, t) && near(t[2], 1.5f), "Hermite values: stride of 3");
    check(AL_Track(data, b2 + 12, 3, 2, 2000, 700, loops, 1, t) && near(t[2], 1.5f), "global sequence loops on its own");

    // game matrices: everything placed 10 along x (row vectors)
    float mats[4][16];
    for (int b = 0; b < 4; b++) {
        memset(mats[b], 0, 64);
        mats[b][0] = mats[b][5] = mats[b][10] = mats[b][15] = 1;
        mats[b][12] = 10;
    }
    float hip[16];
    memcpy(hip, mats[3], 64);
    AL_Apply(data, &mats[0][0], set, n, 2, 2000, 1000, 1.0f);
    // the hand's pivot (1,0,1) + its own lift: turned 90 deg about the shoulder pivot (0,0,1) -> (0,1,1); then +10 x; no translation
    float x = 1 * mats[2][0] + 0 * mats[2][4] + 1 * mats[2][8] + mats[2][12];
    float y = 1 * mats[2][1] + 0 * mats[2][5] + 1 * mats[2][9] + mats[2][13];
    float z = 1 * mats[2][2] + 0 * mats[2][6] + 1 * mats[2][10] + mats[2][14];
    // (its own global track lifts it 1 at 1000 % 400 = 200 ms: z 2)
    check(near(x, 10) && near(y, 1) && near(z, 2), "the hand swings round the shoulder, carried by the root");
    check(memcmp(hip, mats[3], 64) == 0, "bones outside the set are left alone");
    // the shoulder pivot itself stays put
    x = mats[1][8] + mats[1][12];
    z = mats[1][10] + mats[1][14];
    check(near(x, 10) && near(z, 1), "the set's root turns on its pivot");

    // the same with the game's matrices stored as columns
    float cm[4][16];
    for (int b = 0; b < 4; b++) {
        memset(cm[b], 0, 64);
        cm[b][0] = cm[b][5] = cm[b][10] = cm[b][15] = 1;
        cm[b][3] = 10;
    }
    AL_Apply(data, &cm[0][0], set, n, 2, 2000, 1000, 1.0f);
    check(near(cm[2][3], mats[2][12]) && near(cm[2][1 * 4 + 0], mats[2][1]) && near(cm[2][7], mats[2][13]),
          "column layout gets the transposed answer");

    // half weight: halfway between the game's and ours
    float bm[4][16];
    for (int b = 0; b < 4; b++) {
        memset(bm[b], 0, 64);
        bm[b][0] = bm[b][5] = bm[b][10] = bm[b][15] = 1;
        bm[b][12] = 10;
    }
    AL_Apply(data, &bm[0][0], set, n, 2, 2000, 1000, 0.5f);
    check(near(bm[2][13], (0 + mats[2][13]) / 2), "weight 0.5 blends");

    printf("%d ok, %d failed\n", oks, fails);
    return fails ? 1 : 0;
}
