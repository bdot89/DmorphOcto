// Swings a built armour piece on a body's own animation with the helper's code, for wowport's `clothpic` pictures:
//   cloth_run <piece.m2> <in.bin> <out.bin>   in: int bones, frames; float dt, forward speed; frames x bones x 16 floats
// out: int bones (the piece's), frames; the piece's matrices, forward movement taken out again.
#include <stdio.h>
#include <stdlib.h>
#include "ChainSim.h"
#include "ChainPose.h"
static uint8_t *Load(const char *p, long *n) {
    FILE *f = fopen(p, "rb");
    if (!f) {
        exit(2);
    }
    fseek(f, 0, SEEK_END);
    *n = ftell(f);
    rewind(f);
    uint8_t *b = malloc((size_t)*n + 1);
    if (fread(b, 1, (size_t)*n, f) != (size_t)*n) {
        exit(2);
    }
    b[*n] = 0;
    fclose(f);
    return b;
}
// cloth_run check <list.txt>: every marked model in the list (one path a line) stands, runs and is thrown about; one line each.
static int CheckAll(const char *list) {
    FILE *l = fopen(list, "r");
    char path[1024];
    int ok = 0, bad = 0;
    g_chainRowVec = 1;
    while (l && fgets(path, sizeof path, l)) {
        path[strcspn(path, "\r\n")] = 0;
        long n;
        uint8_t *p = Load(path, &n);
        uint32_t nb = *(uint32_t *)(p + 0x34);
        const uint8_t *bones = p + *(uint32_t *)(p + 0x38);
        const char *name = strstr((const char *)p + *(uint32_t *)(p + 0xC), "DMCHAIN");
        static Chain c[CHAIN_MAX];
        ChainLeg leg[2];
        int count = 0, legs = 0, wrong = 0;
        float *mats = calloc(nb, 64), g[3] = { 0, 0, -1 }, still = 0, late = 0, run = 0, shake = 0;
        if (!name || !ChainParse(name, nb, c, &count, leg, &legs)) {
            printf("NO CHAINS %s\n", path);
            bad++;
            continue;
        }
        float t = 0, dt = 1.0f / 60;
        for (int f = 0; f < 60 * 14; f++, t += dt) {
            float x = f < 360 ? 0 : 7 * (t - 6), z = f < 360 ? 0 : 0.08f * sinf(t * 18), a = f < 360 ? 0 : 0.2f * sinf(t * 9);
            if (f > 60 * 10) { // thrown about
                x = 28 + (float)(f % 37) * 0.3f;
                a = (float)(f % 11) * 0.6f;
            }
            float M[16] = { cosf(a), sinf(a), 0, 0, -sinf(a), cosf(a), 0, 0, 0, 0, 1, 0, x, 0, z, 1 };
            for (uint32_t b = 0; b < nb; b++) {
                memcpy(mats + b * 16, M, 64);
            }
            ChainPose(c, count, bones, mats, nb, g, dt, f == 0, 0, NULL, 0);
            for (int k = 0; k < count; k++) {
                float d[3], q[3], len = 0;
                ChainPoint(M, c[k].tip, q);
                for (int i = 0; i < 3; i++) {
                    d[i] = c[k].x[c[k].n][i] - q[i];
                    float e = c[k].tip[i] - ((const float *)(bones + c[k].bone[0] * 108 + 96))[i];
                    len += e * e;
                }
                float m = V3Len(d) / (sqrtf(len) + 0.05f);
                float *to = f < 300 ? &still : f < 360 ? &late : f < 600 ? &run : &shake;
                *to = m > *to ? m : *to;
            }
            for (uint32_t b = 0; b < nb * 16; b++) {
                wrong |= !(fabsf(mats[b]) < 1e3f);
            }
        }
        printf("%s\t%d\tsettles %.2f\trun %.2f\tshake %.2f\t%s\n", wrong ? "BAD" : "ok", count, late, run, shake, path);
        wrong ? bad++ : ok++;
        free(mats);
        free(p);
    }
    printf("TOTAL %d ok, %d bad\n", ok, bad);
    return bad != 0;
}
int main(int ac, char **av) {
    if (ac == 3 && strcmp(av[1], "check") == 0) {
        return CheckAll(av[2]);
    }
    if (ac < 4) {
        return 2;
    }
    long n, m;
    uint8_t *p = Load(av[1], &n), *in = Load(av[2], &m);
    uint32_t nb = *(uint32_t *)(p + 0x34), pn = *(uint32_t *)in, frames = *(uint32_t *)(in + 4);
    float dt = *(float *)(in + 8), speed = *(float *)(in + 12);
    const uint8_t *bones = p + *(uint32_t *)(p + 0x38);
    const char *name = strstr((const char *)p + *(uint32_t *)(p + 0xC), "DMCHAIN");
    static Chain c[CHAIN_MAX];
    ChainLeg leg[2];
    int count = 0, legs = 0;
    if (!name || !ChainParse(name, nb, c, &count, leg, &legs)) {
        puts("no chains");
        return 3;
    }
    float *mats = calloc(nb, 64), g[3] = { 0, 0, -1 }, most = 0;
    FILE *o = fopen(av[3], "wb");
    fwrite(&nb, 4, 1, o);
    fwrite(&frames, 4, 1, o);
    g_chainRowVec = 1;
    for (uint32_t f = 0; f < frames; f++) {
        memcpy(mats, in + 16 + (size_t)f * pn * 64, 64 * (size_t)(pn < nb ? pn : nb));
        float fwd = speed * dt * (float)f;
        for (uint32_t b = 0; b < pn && b < nb; b++) {
            mats[b * 16 + 12] += fwd;
        }
        ChainFollow(bones, mats, pn, nb);
        ChainDown(mats, g);
        ChainPose(c, count, bones, mats, nb, g, dt, f == 0, 0, leg, legs);
        for (int k = 0; k < count; k++) {
            float d[3], t[3];
            ChainPoint(mats, c[k].tip, t);
            for (int i = 0; i < 3; i++) {
                d[i] = c[k].x[c[k].n][i] - t[i];
            }
            most = V3Len(d) > most ? V3Len(d) : most;
        }
        for (uint32_t b = 0; b < nb; b++) {
            mats[b * 16 + 12] -= fwd;
            for (int i = 0; i < 16; i++) {
                if (!(fabsf(mats[b * 16 + i]) < 1e4f)) {
                    puts("BAD NUMBERS");
                    return 4;
                }
            }
        }
        fwrite(mats, 64, nb, o);
    }
    fclose(o);
    printf("%d chain(s), %d leg(s), tip moves %.2f at most\n", count, legs, most);
    return 0;
}
