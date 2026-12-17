// Chain physics step (v42 rope, v44 laws from MoP + Retail model physics), split out of DmorphHelper.c so
// helper/test_chain.c runs the very same code. Pure C: no game memory here.
#pragma once
#include <math.h>
#include <stdint.h>
#include <string.h>
#define CHAIN_MAX 4
#define CHAIN_LEN 16
typedef struct {
    int n;
    uint16_t bone[CHAIN_LEN];
    float tip[3];
    float x[CHAIN_LEN + 1][3], px[CHAIN_LEN + 1][3], anchor[3];
    // v44: the weapon's own Retail physics (wowport chainparams, "/k,c1,c2,hz,dr,ld,hd,hg,hm" after the tip):
    // weld = springs back to its shape; cones in radians (first joint, the others); spring Hz + damping ratio;
    // linear damping per second of the links and of the head; head gravity scale; head mass / link mass.
    int weld;
    float c1, c2, hz, dr, ld, hd, hg, hm;
} Chain;
static const char *ChainNum(const char *s, float *out) { // plain decimal, no locale
    float sign = 1, v = 0, scale = 0;
    if (*s == '-') {
        sign = -1;
        s++;
    }
    for (; (*s >= '0' && *s <= '9') || (*s == '.' && scale == 0); s++) {
        if (*s == '.') {
            scale = 1;
        } else if (scale == 0) {
            v = v * 10 + (float)(*s - '0');
        } else {
            scale *= 0.1f;
            v += (float)(*s - '0') * scale;
        }
    }
    *out = sign * v;
    return s;
}
// After a chain's tip in the marker: "/k,c1,c2,hz,dr,ld,hd,hg,hm" (wowport chainparams) or nothing. Values clamped.
static const char *ChainParams(const char *s, Chain *c) {
    // v42 behaviour when the marker has no physics: free rope, cones 110/70 deg, air damping 1.6 /s
    c->weld = 0;
    c->c1 = 1.92f;
    c->c2 = 1.22f;
    c->hz = c->dr = 0;
    c->ld = c->hd = 1.6f;
    c->hg = c->hm = 1;
    if (*s == '/' && (s[1] == 'w' || s[1] == 's') && s[2] == ',') {
        float v[8];
        int k = 0, weld = s[1] == 'w';
        s += 2;
        while (k < 8 && *s == ',') {
            s = ChainNum(s + 1, &v[k++]);
        }
        if (k == 8) {
            float deg = 3.14159265f / 180.0f;
            c->weld = weld;
            c->c1 = (v[0] < 1 ? 1 : v[0] > 180 ? 180 : v[0]) * deg;
            c->c2 = (v[1] < 1 ? 1 : v[1] > 180 ? 180 : v[1]) * deg;
            c->hz = v[2] < 0 ? 0 : v[2] > 30 ? 30 : v[2];
            c->dr = v[3] < 0 ? 0 : v[3] > 5 ? 5 : v[3];
            c->ld = v[4] < 0 ? 0 : v[4] > 20 ? 20 : v[4];
            c->hd = v[5] < 0 ? 0 : v[5] > 20 ? 20 : v[5];
            c->hg = v[6] < 0 ? 0 : v[6] > 3 ? 3 : v[6];
            c->hm = v[7] < 0.2f ? 0.2f : v[7] > 20 ? 20 : v[7];
        }
    }
    if (*s == '/') { // what is left of a block this helper does not know (newer markers)
        while (*s && *s != ' ' && *s != ';') {
            s++;
        }
    }
    return s;
}
static float V3Len(const float *v) { return sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); }
static float V3Dot(const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
static void ChainLimit(float *d, const float *ref, float limit) {
    float c = V3Dot(d, ref);
    if (c >= cosf(limit)) {
        return;
    }
    float p[3] = { d[0] - ref[0] * c, d[1] - ref[1] * c, d[2] - ref[2] * c }, l = V3Len(p);
    if (l < 1e-5f) {
        return;
    }
    float s = sinf(limit), k = cosf(limit);
    for (int i = 0; i < 3; i++) {
        d[i] = ref[i] * k + p[i] / l * s;
    }
}
// One frame: a = where the game put the chain points now (root pivot .. tip), len = link lengths, rest = the
// points by the root's parent (bend limit of the first link), g = unit down, dt seconds. Moves c->x / c->px.
static void ChainSim(Chain *c, int n, float a[][3], const float *len, float rest[][3], const float *g, float dt) {
    int np = n + 1;
    int steps = (int)(dt / 0.008f) + 1;
    steps = steps > 8 ? 8 : steps;
    // v44 (laws from MoP's and Retail's model physics, the weapon's own values from its marker): linear damping
    // per second for links and head, head gravity scale and mass, and for welds a spring (implicit, so any
    // stiffness is stable) pulling each point to where the weapon's shape puts it from the point before.
    float h = dt / (float)steps;
    float keepL = 1.0f - c->ld * h, keepH = 1.0f - c->hd * h;
    keepL = keepL < 0 ? 0 : keepL;
    keepH = keepH < 0 ? 0 : keepH;
    float om = 6.2831853f * c->hz, spr = c->weld ? om * om : 0, den = 1.0f + h * h * spr + (c->weld ? 2.0f * c->dr * om * h : 0);
    float invW[CHAIN_LEN + 1];
    for (int k = 0; k < np; k++) {
        invW[k] = k == 0 ? 0 : k == np - 1 ? 1.0f / c->hm : 1.0f;
    }
    for (int s = 1; s <= steps; s++) {
        float w = (float)s / (float)steps;
        for (int i = 0; i < 3; i++) {
            c->x[0][i] = c->px[0][i] = c->anchor[i] + (a[0][i] - c->anchor[i]) * w;
        }
        for (int k = 1; k < np; k++) {
            int head = k == np - 1;
            float keep = head ? keepH : keepL, gs = (head ? c->hg : 1.0f) * 10.0f;
            float ld = len[k - 1] > 1e-6f ? len[k - 1] : 1e-6f, rd[3], la = 0;
            for (int i = 0; i < 3; i++) {
                rd[i] = a[k][i] - a[k - 1][i];
                la += rd[i] * rd[i];
            }
            la = la > 1e-12f ? sqrtf(la) : 1;
            for (int i = 0; i < 3; i++) {
                float v = (c->x[k][i] - c->px[k][i]) * keep;
                float tgt = c->x[k - 1][i] + rd[i] / la * ld;
                c->px[k][i] = c->x[k][i];
                c->x[k][i] += (v + h * h * (spr * (tgt - c->x[k][i]) + g[i] * gs)) / den;
            }
        }
        for (int it = 0; it < 6; it++) {
            for (int k = 0; k < n; k++) {
                float d[3] = { c->x[k + 1][0] - c->x[k][0], c->x[k + 1][1] - c->x[k][1], c->x[k + 1][2] - c->x[k][2] };
                float l = V3Len(d);
                if (l < 1e-6f) {
                    continue;
                }
                float f = (l - len[k]) / l, ws = invW[k] + invW[k + 1];
                if (ws < 1e-6f) {
                    continue;
                }
                for (int i = 0; i < 3; i++) { // heavier end moves less
                    c->x[k][i] += d[i] * f * invW[k] / ws;
                    c->x[k + 1][i] -= d[i] * f * invW[k + 1] / ws;
                }
            }
        }
        // bend limits, lengths exact: first link within c1 of its rest line, the others c2 of the last (v42: 110/70 deg)
        for (int k = 0; k < n; k++) {
            float d[3] = { c->x[k + 1][0] - c->x[k][0], c->x[k + 1][1] - c->x[k][1], c->x[k + 1][2] - c->x[k][2] };
            float ref[3];
            if (k == 0) {
                for (int i = 0; i < 3; i++) {
                    ref[i] = rest[1][i] - rest[0][i];
                }
            } else {
                for (int i = 0; i < 3; i++) {
                    ref[i] = c->x[k][i] - c->x[k - 1][i];
                }
            }
            float l = V3Len(d), lr = V3Len(ref);
            if (l < 1e-6f || lr < 1e-6f) {
                continue;
            }
            for (int i = 0; i < 3; i++) {
                d[i] /= l;
                ref[i] /= lr;
            }
            ChainLimit(d, ref, k == 0 ? c->c1 : c->c2);
            for (int i = 0; i < 3; i++) {
                c->x[k + 1][i] = c->x[k][i] + d[i] * len[k];
            }
        }
    }
}
