// Where a chain's bones go (v42 for weapons, v49 also armour that swings), split out of DmorphHelper.c so
// helper/test_cloth.c runs the very same code. Pure C: only the arrays it is given. Needs ChainSim.h first.
#pragma once
static int g_chainRowVec = -1; // matrices: translation in [12..14] (1) or [3,7,11] (0); -1 until seen
static void ChainPoint(const float *m, const float *p, float *o) {
    for (int i = 0; i < 3; i++) {
        o[i] = g_chainRowVec ? p[0] * m[i] + p[1] * m[4 + i] + p[2] * m[8 + i] + m[12 + i]
                             : m[4 * i] * p[0] + m[4 * i + 1] * p[1] + m[4 * i + 2] * p[2] + m[4 * i + 3];
    }
}
static void ChainAxis(const float *m, int axis, float *o) {
    for (int i = 0; i < 3; i++) {
        o[i] = g_chainRowVec ? m[4 * axis + i] : m[4 * i + axis];
    }
}
static void ChainSetAxis(float *m, int axis, const float *v) { // axis 3 = translation
    for (int i = 0; i < 3; i++) {
        if (g_chainRowVec) {
            m[4 * axis + i] = v[i];
        } else {
            m[4 * i + axis] = v[i];
        }
    }
}
// R (3x3, R*v) turning unit a onto unit b, the shortest way.
static void ChainTurn(const float *a, const float *b, float R[9]) {
    float c[3] = { a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
    float w = 1 + V3Dot(a, b), q[4];
    if (w < 1e-5f) { // opposite: half a turn about any axis square to a
        float ax[3] = { 0, -a[2], a[1] };
        if (V3Len(ax) < 1e-3f) {
            ax[0] = a[2];
            ax[1] = 0;
            ax[2] = -a[0];
        }
        float l = V3Len(ax);
        q[0] = 0;
        q[1] = ax[0] / l;
        q[2] = ax[1] / l;
        q[3] = ax[2] / l;
    } else {
        float l = sqrtf(w * w + V3Dot(c, c));
        q[0] = w / l;
        q[1] = c[0] / l;
        q[2] = c[1] / l;
        q[3] = c[2] / l;
    }
    float qw = q[0], x = q[1], y = q[2], z = q[3];
    R[0] = 1 - 2 * (y * y + z * z); R[1] = 2 * (x * y - z * qw);     R[2] = 2 * (x * z + y * qw);
    R[3] = 2 * (x * y + z * qw);     R[4] = 1 - 2 * (x * x + z * z); R[5] = 2 * (y * z - x * qw);
    R[6] = 2 * (x * z - y * qw);     R[7] = 2 * (y * z + x * qw);     R[8] = 1 - 2 * (x * x + y * y);
}
static void ChainRot(const float R[9], const float *v, float *o) {
    float t[3] = { R[0] * v[0] + R[1] * v[1] + R[2] * v[2], R[3] * v[0] + R[4] * v[1] + R[5] * v[2],
                   R[6] * v[0] + R[7] * v[1] + R[8] * v[2] };
    o[0] = t[0];
    o[1] = t[1];
    o[2] = t[2];
}
#define PIV(b) ((const float *)(bones + (b) * 108 + 96))
#define PAR(b) (*(const int16_t *)(bones + (b) * 108 + 8))
#define MAT(b) (mats + (b) * 16)
// Which way round the matrices are, from one that is away from the origin -> 1 once known.
static int ChainLayout(const float *m) {
    if (g_chainRowVec < 0) {
        if (fabsf(m[3]) + fabsf(m[7]) + fabsf(m[11]) > 1e-3f) {
            g_chainRowVec = 0;
        } else if (fabsf(m[12]) + fabsf(m[13]) + fabsf(m[14]) > 1e-3f) {
            g_chainRowVec = 1;
        }
    }
    return g_chainRowVec >= 0;
}
// Down = against the z axis of the wearer's bone 0 (a character stands up along it).
static void ChainDown(const float *pm, float *g) {
    float up[3];
    ChainAxis(pm, 2, up);
    float l = V3Len(up);
    if (l > 1e-4f && l < 1e4f) {
        for (int i = 0; i < 3; i++) {
            g[i] = -up[i] / l;
        }
    }
}
// Bones from..nb-1 have no motion of their own: each stands where its parent does (parents come first).
static void ChainFollow(const uint8_t *bones, float *mats, uint32_t from, uint32_t nb) {
    for (uint32_t b = from; b < nb; b++) {
        int p = PAR(b);
        if (p >= 0 && (uint32_t)p < b) {
            memcpy(MAT(b), MAT(p), 64);
        }
    }
}
// v49: a leg the cloth stays in front of: "!hip,knee,ankle,r1,r2" (bones, thigh and shin radius in the model's units).
typedef struct {
    uint16_t bone[3];
    float r[2];
} ChainLeg;
static const char *ChainLegParse(const char *s, uint32_t nb, ChainLeg *leg) { // s at '!' -> after it, NULL if no good
    float v[5];
    for (int k = 0; k < 5; k++) {
        if (*s != (k ? ',' : '!')) {
            return NULL;
        }
        s = ChainNum(s + 1, &v[k]);
    }
    for (int k = 0; k < 3; k++) {
        if (v[k] < 0 || v[k] >= (float)nb) {
            return NULL;
        }
        leg->bone[k] = (uint16_t)v[k];
    }
    leg->r[0] = v[3] > 1 ? 1 : v[3];
    leg->r[1] = v[4] > 1 ? 1 : v[4];
    return s;
}
// v49: the loincloth behind a chain: "^b1,b2,b3,w1,w2,room" for each link's end (b1 -1 = none there).
static const char *ChainFlapParse(const char *s, uint32_t nb, Chain *c) { // s at '^' -> after it
    int k = 0;
    c->flapN = 0;
    for (; *s == '^'; k++) {
        float v[6] = { -1, 0, 0, 0, 0, 0 };
        for (int i = 0; i < 6 && (i == 0 || *s == ','); i++) {
            s = ChainNum(s + 1, &v[i]);
        }
        if (k >= c->n) {
            continue;
        }
        int ok = 1;
        for (int i = 0; i < 3; i++) {
            ok &= v[i] >= 0 && v[i] < (float)nb;
            c->flap[k].b[i] = (int16_t)(ok ? v[i] : 0);
        }
        c->flap[k].w[0] = v[3];
        c->flap[k].w[1] = v[4];
        c->flap[k].w[2] = 1 - v[3] - v[4];
        c->flap[k].room = v[5] < 0 ? 0 : v[5] > 0.2f ? 0.2f : v[5];
        if (!ok) {
            c->flap[k].b[0] = -1;
        }
    }
    c->flapN = k < c->n ? k : c->n;
    return s;
}
// Vector square to the bone line a-b from the line to p, with up to `ease` of its sideways part left out: cloth is wider
// than its chain, so a leg beside the chain still meets it. u = the line's direction.
static void ChainOff(const float *p, const float *a, const float *u, const float *side, float ease, float *d) {
    float ap[3] = { p[0] - a[0], p[1] - a[1], p[2] - a[2] }, s = V3Dot(ap, side), cut = s > ease ? ease : s < -ease ? -ease : s;
    for (int i = 0; i < 3; i++) {
        ap[i] -= side[i] * cut;
    }
    float t = V3Dot(ap, u);
    for (int i = 0; i < 3; i++) {
        d[i] = ap[i] - u[i] * t;
    }
}
static float ChainLine(const float *a, const float *b, float *u) { // unit a -> b, returns the length
    for (int i = 0; i < 3; i++) {
        u[i] = b[i] - a[i];
    }
    float l = V3Len(u);
    for (int i = 0; i < 3; i++) {
        u[i] = l > 1e-6f ? u[i] / l : 0;
    }
    return l;
}
// How far point k of a chain (at p) still has to go along f to be clear of the legs; 0 = clear. A point that lies
// closer to a leg as made keeps that distance: cloth that touches the leg at rest does not jump away from it.
typedef struct {
    const uint8_t *bones;
    const float *mats;
    const ChainLeg *leg;
    int legs;
    float f[3], side[3], sf, ss, way;
    const float *root, *rootBind; // where the chain is fixed, now and as made
} ChainBody;
// The marker "DMCHAIN <bone,...@x,y,z>[/physics] ...[!leg...];" -> chains read.
static int ChainParse(const char *s, uint32_t nb, Chain *ch, int *count, ChainLeg *leg, int *legs) {
    *count = 0;
    *legs = 0;
    s += 7;
    while (*s == ' ' && *count < CHAIN_MAX) {
        s++;
        Chain *c = &ch[*count];
        c->n = 0;
        while (*s >= '0' && *s <= '9') {
            uint32_t b = 0;
            while (*s >= '0' && *s <= '9') {
                b = b * 10 + (uint32_t)(*s++ - '0');
            }
            if (b >= nb || c->n >= CHAIN_LEN) {
                return *count;
            }
            c->bone[c->n++] = (uint16_t)b;
            if (*s == ',') {
                s++;
            }
        }
        if (*s != '@' || c->n == 0) {
            return *count;
        }
        s = ChainNum(s + 1, &c->tip[0]);
        if (*s++ != ',') {
            return *count;
        }
        s = ChainNum(s, &c->tip[1]);
        if (*s++ != ',') {
            return *count;
        }
        s = ChainNum(s, &c->tip[2]);
        s = ChainParams(s, c);
        if (*s == '^') {
            s = ChainFlapParse(s, nb, c);
        }
        (*count)++;
    }
    for (int i = 1; i < *count; i++) { // a chain that hangs from another comes after it (bones are numbered parents first)
        for (int k = i; k > 0 && ch[k].bone[0] < ch[k - 1].bone[0]; k--) {
            Chain t = ch[k];
            ch[k] = ch[k - 1];
            ch[k - 1] = t;
        }
    }
    while (s && *s == '!' && *legs < 2) {
        s = ChainLegParse(s, nb, &leg[*legs]);
        *legs += s != NULL;
    }
    return *count;
}
#define CHAIN_WIDE 2.2f // half a cloth's width, in thigh or shin radii
static float ChainBehind(const ChainBody *w, const float *bind, const float *p) {
    static const float SIDE[3] = { 0, 1, 0 };
    const uint8_t *bones = w->bones;
    const float *mats = w->mats;
    // the body is behind it: no further back than 20 degrees from how it was made
    float gone[3], made0[3], most;
    for (int i = 0; i < 3; i++) {
        gone[i] = p[i] - w->root[i];
        made0[i] = bind[i] - w->rootBind[i];
    }
    most = (made0[0] * w->way - 0.35f * V3Len(made0)) * w->sf - V3Dot(gone, w->f);
    most = most > 0 ? most : 0;
    for (int g = 0; g < w->legs; g++) {
        for (int part = 0; part < 2; part++) {
            uint32_t b0 = w->leg[g].bone[part], b1 = w->leg[g].bone[part + 1];
            float r = w->leg[g].r[part], d[3], p0[3], p1[3], u[3], fp[3];
            if (ChainLine(PIV(b0), PIV(b1), u) < 1e-4f) {
                continue;
            }
            ChainOff(bind, PIV(b0), u, SIDE, CHAIN_WIDE * r, d);
            float made = V3Len(d), ahead = d[0] * w->way; // ahead < 0: made behind this leg's line (legs bent as made)
            made = ahead > 0 ? made : ahead;
            float rr = (made < r ? made : r) * w->sf;
            ChainPoint(MAT(b0), PIV(b0), p0);
            ChainPoint(MAT(b1), PIV(b1), p1);
            float along = ChainLine(p0, p1, u), fu = V3Dot(w->f, u);
            if (along < 1e-4f) {
                continue;
            }
            ChainOff(p, p0, u, w->side, CHAIN_WIDE * r * w->ss, d);
            for (int i = 0; i < 3; i++) {
                fp[i] = w->f[i] - u[i] * fu; // forward, square to the leg
            }
            float ff = V3Dot(fp, fp), df = V3Dot(d, fp), beside = V3Dot(d, d) - df * df / (ff > 0.05f ? ff : 0.05f);
            float keep = rr > 0 ? rr * rr - beside : r * r * w->sf * w->sf - beside;
            if (ff < 0.05f || keep <= 0) {
                continue; // leg lifted level, or the cloth passes beside it
            }
            float push = ((rr > 0 ? sqrtf(keep) : rr) - df / sqrtf(ff)) / sqrtf(ff), at = 0; // at = where along the leg it would lie: past the ends is no leg
            for (int i = 0; i < 3; i++) {
                at += (p[i] + w->f[i] * push - p0[i]) * u[i];
            }
            if (at >= -0.1f * along && at <= 1.1f * along && push > most) {
                most = push;
            }
        }
    }
    return most;
}
// Turns each link forward (back for cloth that hangs behind) until its end is clear of the legs; lengths stay exact.
static void ChainLegs(Chain *c, const uint8_t *bones, const float *mats, const float *rm, const ChainLeg *leg, int legs, const float *len,
                      float rest[][3], const float *a0, float dt) {
    ChainBody w = { bones, mats, leg, legs, { 0 }, { 0 }, 0, 0, PIV(c->bone[0])[0] < PIV(leg[0].bone[0])[0] ? -1.0f : 1.0f, c->x[0], PIV(c->bone[0]) };
    ChainAxis(rm, 0, w.f);
    ChainAxis(rm, 1, w.side);
    w.sf = V3Len(w.f);
    w.ss = V3Len(w.side);
    if (w.sf < 1e-5f || w.ss < 1e-5f) {
        return;
    }
    for (int i = 0; i < 3; i++) {
        w.f[i] *= w.way / w.sf;
        w.side[i] /= w.ss;
    }
    float moved[3] = { 0, 0, 0 };
    float mid = dt * 16 > 1 ? 1 : dt * 16; // a cloth hardly folds sideways: back to its middle within a tenth of a second or so
    for (int k = 1; k <= c->n; k++) {
        const float *bind = k < c->n ? PIV(c->bone[k]) : c->tip;
        float was[3], d[3], e[3];
        memcpy(was, c->x[k], sizeof was);
        for (int i = 0; i < 3; i++) {
            c->x[k][i] += moved[i]; // what hangs below a moved link comes along
            d[i] = c->x[k][i] - c->x[k - 1][i];
        }
        float so = 0, l;
        for (int i = 0; i < 3; i++) {
            so += (d[i] - rest[k][i] + rest[k - 1][i]) * w.side[i];
        }
        for (int i = 0; i < 3; i++) {
            d[i] -= w.side[i] * so * mid;
        }
        l = V3Len(d);
        for (int i = 0; i < 3 && l > 1e-6f; i++) {
            c->x[k][i] = c->x[k - 1][i] + d[i] / l * len[k - 1];
        }
        if (l > 1e-6f && ChainBehind(&w, bind, c->x[k]) > 1e-4f * w.sf) {
            for (int i = 0; i < 3; i++) {
                d[i] /= l;
            }
            float df = V3Dot(d, w.f), el;
            for (int i = 0; i < 3; i++) {
                e[i] = w.f[i] - d[i] * df;
            }
            el = V3Len(e);
            if (el > 1e-4f) {
                float lo = 0, hi = acosf(df < -1 ? -1 : df > 1 ? 1 : df) + 0.35f, p[3];
                for (int it = 0; it < 12; it++) {
                    float m = 0.5f * (lo + hi), cm = cosf(m), sm = sinf(m) / el;
                    for (int i = 0; i < 3; i++) {
                        p[i] = c->x[k - 1][i] + (d[i] * cm + e[i] * sm) * len[k - 1];
                    }
                    if (ChainBehind(&w, bind, p) > 1e-4f * w.sf) {
                        lo = m;
                    } else {
                        hi = m;
                    }
                }
                float cm = cosf(hi), sm = sinf(hi) / el;
                for (int i = 0; i < 3; i++) {
                    c->x[k][i] = c->x[k - 1][i] + (d[i] * cm + e[i] * sm) * len[k - 1];
                }
            }
        }
        for (int i = 0; i < 3; i++) { // moved, not thrown
            moved[i] = c->x[k][i] - was[i];
            c->px[k][i] += moved[i];
        }
        float vs = 0; // sideways speed against the belt's own fades too
        for (int i = 0; i < 3; i++) {
            vs += (c->x[k][i] - c->px[k][i] - a0[i] + c->anchor[i]) * w.side[i];
        }
        for (int i = 0; i < 3; i++) {
            c->px[k][i] += w.side[i] * vs * mid;
        }
    }
}
// How far link end k (1..n) at p is behind the loincloth, square to the cloth where its bones carry it now; n = the way out.
static float ChainFlap(const uint8_t *bones, const float *mats, const Chain *c, int k, const float *p, float *n) {
    if (k > c->flapN || c->flap[k - 1].b[0] < 0) {
        return 0;
    }
    const float *bind = k < c->n ? PIV(c->bone[k]) : c->tip;
    float q[3] = { 0, 0, 0 }, t[3], l;
    n[0] = n[1] = n[2] = 0;
    for (int j = 0; j < 3; j++) {
        const float *m = MAT(c->flap[k - 1].b[j]);
        float s = c->flap[k - 1].w[j];
        ChainPoint(m, bind, t);
        for (int i = 0; i < 3; i++) {
            q[i] += t[i] * s;
        }
        ChainAxis(m, 0, t);
        for (int i = 0; i < 3; i++) {
            n[i] += t[i] * s;
        }
    }
    l = V3Len(n);
    if (l < 1e-5f) {
        return 0;
    }
    float need = -c->flap[k - 1].room * l;
    for (int i = 0; i < 3; i++) {
        n[i] /= l;
        need += (q[i] - p[i]) * n[i];
    }
    return need > 0 ? need : 0;
}
// After the step: no link whips round faster than CHAIN_WHIP (was = its directions before the step), and each link end
// comes to the front of the loincloth, straight off the cloth, lengths exact.
#define CHAIN_WHIP 20.0f // radians a second
#ifndef CHAIN_SLIDE
#define CHAIN_SLIDE 2.0f
#endif
static void ChainCloth(Chain *c, const uint8_t *bones, const float *mats, const float *len, float was[][3], float dt) {
    float moved[3] = { 0, 0, 0 };
    for (int k = 1; k <= c->n; k++) {
        float old[3], d[3], n[3], l;
        memcpy(old, c->x[k], sizeof old);
        for (int i = 0; i < 3; i++) {
            d[i] = c->x[k][i] + moved[i] - c->x[k - 1][i];
        }
        l = V3Len(d);
        float lw = V3Len(was[k]);
        if (l > 1e-6f && lw > 1e-6f) {
            for (int i = 0; i < 3; i++) {
                d[i] /= l;
                was[k][i] /= lw;
            }
            ChainLimit(d, was[k], CHAIN_WHIP * dt > 3 ? 3 : CHAIN_WHIP * dt);
        }
        for (int it = 0; it < 8; it++) {
            float p[3], in;
            for (int i = 0; i < 3; i++) {
                p[i] = c->x[k - 1][i] + d[i] * len[k - 1];
            }
            in = ChainFlap(bones, mats, c, k, p, n);
            if (in <= 1e-5f * len[k - 1]) {
                break;
            }
            // turn d towards n just as far as it takes: its share along n goes up by in / length, the rest shrinks
            float a = V3Dot(d, n), b = a + in / len[k - 1], r[3], rl;
            b = b > 0.999f ? 0.999f : b;
            for (int i = 0; i < 3; i++) {
                r[i] = d[i] - n[i] * a;
            }
            rl = V3Len(r);
            if (rl < 1e-4f) {
                break;
            }
            float s = sqrtf(1 - b * b) / rl;
            for (int i = 0; i < 3; i++) {
                d[i] = n[i] * b + r[i] * s;
            }
        }
        // still behind: a knee threw the cloth further out than this link reaches (short links, a Draenei running). It slides
        // straight off the cloth, at most CHAIN_SLIDE of its length.
        float p[3], in, out;
        for (int i = 0; i < 3; i++) {
            p[i] = c->x[k - 1][i] + d[i] * len[k - 1];
        }
        in = ChainFlap(bones, mats, c, k, p, n);
        out = in > CHAIN_SLIDE * len[k - 1] ? CHAIN_SLIDE * len[k - 1] : in;
        for (int i = 0; i < 3; i++) { // moved, not thrown
            c->x[k][i] = p[i] + (in > 0 ? n[i] * out : 0);
            moved[i] = c->x[k][i] - old[i];
            c->px[k][i] += moved[i];
        }
    }
}
// One frame of a model's chains: mats = where the game put the bones; every chain bone, and all under it, is turned so
// its link lies along the rope. reset = start hanging as made; again = same frame a second time: same swing, no step.
static void ChainPose(Chain *chains, int count, const uint8_t *bones, float *mats, uint32_t nb, const float *g, float dt,
                      int reset, int again, const ChainLeg *leg, int legs) {
    // affine per chain bone: q -> R (q - from) + to
    float R[CHAIN_LEN][9], from[CHAIN_LEN][3], to[CHAIN_LEN][3];
    for (int ci = 0; ci < count; ci++) {
        Chain *c = &chains[ci];
        int n = c->n, np = n + 1;
        float a[CHAIN_LEN + 1][3], len[CHAIN_LEN], rest[CHAIN_LEN + 1][3];
        for (int k = 0; k < n; k++) {
            ChainPoint(MAT(c->bone[k]), PIV(c->bone[k]), a[k]);
        }
        ChainPoint(MAT(c->bone[n - 1]), c->tip, a[n]);
        int pr = PAR(c->bone[0]);
        const float *rm = MAT(pr >= 0 && (uint32_t)pr < nb ? (uint32_t)pr : c->bone[0]);
        for (int k = 0; k < n; k++) {
            ChainPoint(rm, PIV(c->bone[k]), rest[k]);
        }
        ChainPoint(rm, c->tip, rest[n]);
        for (int k = 0; k < n; k++) {
            float d[3] = { a[k + 1][0] - a[k][0], a[k + 1][1] - a[k][1], a[k + 1][2] - a[k][2] };
            len[k] = V3Len(d);
        }
        float jump[3] = { a[0][0] - c->anchor[0], a[0][1] - c->anchor[1], a[0][2] - c->anchor[2] };
        if (reset || V3Len(jump) > 20.0f) {
            memcpy(c->x, a, sizeof(float) * 3 * np);
            memcpy(c->px, a, sizeof(float) * 3 * np);
        } else if (again) {
            for (int k = 0; k < np; k++) { // the same swing, wherever the root is now
                for (int i = 0; i < 3; i++) {
                    c->x[k][i] += jump[i];
                    c->px[k][i] += jump[i];
                }
            }
        } else {
            float was[CHAIN_LEN + 1][3];
            for (int k = 1; k < np; k++) {
                for (int i = 0; i < 3; i++) {
                    was[k][i] = c->x[k][i] - c->x[k - 1][i];
                }
            }
            ChainSim(c, n, a, len, rest, g, dt);
            if (legs > 0) {
                ChainLegs(c, bones, mats, rm, leg, legs, len, rest, a[0], dt);
                ChainCloth(c, bones, mats, len, was, dt);
            }
        }
        memcpy(c->anchor, a[0], sizeof c->anchor);
        for (int k = 0; k < n; k++) {
            float d0[3], d1[3];
            for (int i = 0; i < 3; i++) {
                d0[i] = a[k + 1][i] - a[k][i];
                d1[i] = c->x[k + 1][i] - c->x[k][i];
            }
            float l0 = V3Len(d0), l1 = V3Len(d1);
            if (l0 < 1e-6f || l1 < 1e-6f) {
                memcpy(R[k], (const float[9]){ 1, 0, 0, 0, 1, 0, 0, 0, 1 }, sizeof R[k]);
            } else {
                for (int i = 0; i < 3; i++) {
                    d0[i] /= l0;
                    d1[i] /= l1;
                }
                ChainTurn(d0, d1, R[k]);
            }
            memcpy(from[k], a[k], sizeof from[k]);
            memcpy(to[k], c->x[k], sizeof to[k]);
        }
        // every bone under this chain follows its nearest link, also a chain that hangs from it (that one is next)
        for (uint32_t b = c->bone[0]; b < nb; b++) {
            int k = -1, depth = 0;
            for (int p = (int)b; p >= 0 && (uint32_t)p < nb && depth < 64 && k < 0; p = PAR(p), depth++) {
                for (int y = 0; y < n; y++) {
                    if (c->bone[y] == (uint16_t)p) {
                        k = y;
                        break;
                    }
                }
            }
            if (k < 0) {
                continue;
            }
            float *m = MAT(b), t[3];
            for (int axis = 0; axis < 3; axis++) {
                float v[3];
                ChainAxis(m, axis, v);
                ChainRot(R[k], v, v);
                ChainSetAxis(m, axis, v);
            }
            ChainAxis(m, 3, t);
            for (int i = 0; i < 3; i++) {
                t[i] -= from[k][i];
            }
            ChainRot(R[k], t, t);
            for (int i = 0; i < 3; i++) {
                t[i] += to[k][i];
            }
            ChainSetAxis(m, 3, t);
        }
    }
}
#undef PIV
#undef PAR
#undef MAT
