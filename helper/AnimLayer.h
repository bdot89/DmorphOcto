// AnimLayer.h: partial-body animation layers (DmorphHelper v46), after MoP 5.4.8's AnimKit.
// MoP plays a second animation on a BONE SET (AnimKitBoneSet: a key bone and everything under it) while the rest of the
// body keeps its own. 1.12 has one animation per model, so the helper evaluates the layer's sequence itself, from the
// 1.12 (v256) M2 the game has loaded, and overwrites the set's bone matrices at the end of the game's bone loop.
// Pure C (no Windows calls): helper/test_layer.c checks it with gcc on the PC.
//
// v256 bone (108 bytes): keyBone i32 +0, flags u32 +4, parent i16 +8, tracks translation +12, rotation +40, scale +68
// (28 bytes each: interpolation u16, global sequence i16, ranges {n, at}, times {n, at}, values {n, at}), pivot +96.
// A track's ranges are per sequence (first, last key); times are on the model's whole timeline (sequence start + ms);
// a global-sequence track loops on its own length instead. Values: float3 / float4 quaternion (x y z w); Hermite and
// Bezier (2, 3) keep value, in, out per key. The game turns some arrays into pointers, leaves others as file offsets.
// Matrices are row vectors (v * M): bone = T(-pivot) S R T(translation) T(pivot) * parent (wowport Pose.cs, which matches
// how the client skins). The game's own copy may be stored the other way round (column vectors): AL_Compose handles both.
#pragma once
#include <stdint.h>
#include <string.h>
#include <math.h>

#define AL_BONE_SIZE 108
#define AL_SEQ_SIZE 68
#define AL_MAX_BONES 256

static const uint8_t *AL_Ptr(const uint8_t *data, uint32_t v) {
    if (v == 0) {
        return NULL;
    }
    return v >= (uint32_t)(uintptr_t)data ? (const uint8_t *)(uintptr_t)v : data + v;
}
static uint32_t AL_U32(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}
static float AL_F(const uint8_t *p) {
    float v;
    memcpy(&v, p, 4);
    return v;
}

// The first sequence (not an alias) playing animation `anim`, or -1. -> start, end (ms on the timeline).
static int AL_FindSequence(const uint8_t *data, uint32_t anim, uint32_t *start, uint32_t *end) {
    uint32_t n = AL_U32(data + 0x1C);
    const uint8_t *s = AL_Ptr(data, AL_U32(data + 0x20));
    if (!s || n > 2000) {
        return -1;
    }
    for (uint32_t i = 0; i < n; i++) {
        const uint8_t *q = s + i * AL_SEQ_SIZE;
        uint16_t id;
        memcpy(&id, q, 2);
        if (id == anim && !(AL_U32(q + 16) & 0x40)) {
            *start = AL_U32(q + 4);
            *end = AL_U32(q + 8);
            return (int)i;
        }
    }
    return -1;
}

// The bone with key bone `key` (lookup table at 0x3C/0x40, else the bones' own key field), or -1.
static int AL_KeyBone(const uint8_t *data, int key) {
    uint32_t nb = AL_U32(data + 0x34);
    const uint8_t *bones = AL_Ptr(data, AL_U32(data + 0x38));
    if (!bones || nb == 0 || nb > AL_MAX_BONES) {
        return -1;
    }
    uint32_t nk = AL_U32(data + 0x3C);
    const uint8_t *keys = AL_Ptr(data, AL_U32(data + 0x40));
    if (keys && key >= 0 && (uint32_t)key < nk && nk < 64) {
        int16_t b;
        memcpy(&b, keys + key * 2, 2);
        if (b >= 0 && (uint32_t)b < nb) {
            return b;
        }
    }
    for (uint32_t b = 0; b < nb; b++) {
        if ((int32_t)AL_U32(bones + b * AL_BONE_SIZE) == key) {
            return (int)b;
        }
    }
    return -1;
}
static int AL_Parent(const uint8_t *bones, uint32_t b) {
    int16_t p;
    memcpy(&p, bones + b * AL_BONE_SIZE + 8, 2);
    return p;
}
// Bones in the set of `root` (it and everything under it), parents before children. -> count (0 = none).
static int AL_BoneSet(const uint8_t *data, int root, uint16_t *out, int max) {
    uint32_t nb = AL_U32(data + 0x34);
    const uint8_t *bones = AL_Ptr(data, AL_U32(data + 0x38));
    if (!bones || root < 0 || (uint32_t)root >= nb || nb > AL_MAX_BONES) {
        return 0;
    }
    uint8_t in[AL_MAX_BONES] = { 0 };
    int n = 0;
    in[root] = 1;
    out[n++] = (uint16_t)root;
    // repeat until nothing new: works whatever order the file keeps its bones in
    for (int changed = 1; changed && n < max;) {
        changed = 0;
        for (uint32_t b = 0; b < nb && n < max; b++) {
            int p = AL_Parent(bones, b);
            if (!in[b] && p >= 0 && (uint32_t)p < nb && p != (int)b && in[p]) {
                in[b] = 1;
                out[n++] = (uint16_t)b;
                changed = 1;
            }
        }
    }
    return n;
}

// A track's value at `ms` into sequence `seq` (whose timeline starts at `start`), or 0 (the default stands).
static int AL_Track(const uint8_t *data, const uint8_t *tr, int size, int seq, uint32_t start, uint32_t ms,
                    const uint32_t *loops, uint32_t nloops, float *out) {
    uint16_t interp;
    int16_t gs;
    memcpy(&interp, tr, 2);
    memcpy(&gs, tr + 2, 2);
    uint32_t nr = AL_U32(tr + 4), nt = AL_U32(tr + 12), nv = AL_U32(tr + 20);
    const uint8_t *ranges = AL_Ptr(data, AL_U32(tr + 8));
    const uint8_t *times = AL_Ptr(data, AL_U32(tr + 16));
    const uint8_t *vals = AL_Ptr(data, AL_U32(tr + 24));
    if (nt == 0 || !times || !vals || nv < nt) {
        return 0;
    }
    int stride = interp >= 2 ? size * 3 : size;
    uint32_t s = 0, e = nt - 1, t;
    if (gs >= 0) {
        uint32_t len = (uint32_t)gs < nloops ? loops[gs] : 0;
        t = len ? ms % len : ms;
    } else {
        if (!ranges || (uint32_t)seq >= nr) {
            return 0;
        }
        s = AL_U32(ranges + seq * 8);
        e = AL_U32(ranges + seq * 8 + 4);
        if (s > e || e >= nt) {
            return 0;
        }
        t = start + ms;
    }
    #define AL_VAL(k, c) AL_F(vals + ((k) * stride + (c)) * 4)
    uint32_t k0 = s, k1 = s;
    float w = 0;
    if (s != e && t > AL_U32(times + s * 4)) {
        k0 = k1 = e;
        for (uint32_t k = s; k < e; k++) {
            uint32_t t0 = AL_U32(times + k * 4), t1 = AL_U32(times + (k + 1) * 4);
            if (t < t1) {
                k0 = k;
                k1 = k + 1;
                w = t1 > t0 ? (float)(t - t0) / (float)(t1 - t0) : 0;
                break;
            }
        }
    }
    float sign = 1;
    if (size == 4) { // the shorter way round
        float d = 0;
        for (int c = 0; c < 4; c++) {
            d += AL_VAL(k0, c) * AL_VAL(k1, c);
        }
        sign = d < 0 ? -1.0f : 1.0f;
    }
    for (int c = 0; c < size; c++) {
        out[c] = AL_VAL(k0, c) + (sign * AL_VAL(k1, c) - AL_VAL(k0, c)) * w;
    }
    #undef AL_VAL
    if (size == 4) {
        float l = sqrtf(out[0] * out[0] + out[1] * out[1] + out[2] * out[2] + out[3] * out[3]);
        if (l < 1e-6f) {
            out[0] = out[1] = out[2] = 0;
            out[3] = 1;
        } else {
            for (int c = 0; c < 4; c++) {
                out[c] /= l;
            }
        }
    }
    return 1;
}

// Bone b's own matrix (row vectors, 4x4) at ms into seq.
static void AL_Local(const uint8_t *data, const uint8_t *bone, int seq, uint32_t start, uint32_t ms,
                     const uint32_t *loops, uint32_t nloops, float m[16]) {
    float t[3] = { 0, 0, 0 }, q[4] = { 0, 0, 0, 1 }, s[3] = { 1, 1, 1 }, p[3];
    AL_Track(data, bone + 12, 3, seq, start, ms, loops, nloops, t);
    AL_Track(data, bone + 40, 4, seq, start, ms, loops, nloops, q);
    AL_Track(data, bone + 68, 3, seq, start, ms, loops, nloops, s);
    for (int i = 0; i < 3; i++) {
        p[i] = AL_F(bone + 96 + i * 4);
    }
    float x = q[0], y = q[1], z = q[2], w = q[3];
    float r[3][3] = {
        { 1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w) },
        { 2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w) },
        { 2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y) },
    };
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++) {
            m[i * 4 + j] = s[i] * r[i][j];
        }
        m[i * 4 + 3] = 0;
    }
    for (int j = 0; j < 3; j++) {
        float v = 0;
        for (int i = 0; i < 3; i++) {
            v += -p[i] * s[i] * r[i][j];
        }
        m[12 + j] = v + t[j] + p[j];
    }
    m[15] = 1;
}

// out = a * b (row vectors).
static void AL_Mul(const float a[16], const float b[16], float out[16]) {
    float o[16];
    for (int i = 0; i < 4; i++) {
        for (int j = 0; j < 4; j++) {
            o[i * 4 + j] = a[i * 4] * b[j] + a[i * 4 + 1] * b[4 + j] + a[i * 4 + 2] * b[8 + j] + a[i * 4 + 3] * b[12 + j];
        }
    }
    memcpy(out, o, sizeof o);
}
static void AL_Transpose(const float a[16], float out[16]) {
    float o[16];
    for (int i = 0; i < 4; i++) {
        for (int j = 0; j < 4; j++) {
            o[j * 4 + i] = a[i * 4 + j];
        }
    }
    memcpy(out, o, sizeof o);
}
// The game's matrices: row vectors (translation in 12..14) or columns (3, 7, 11): decided once, from the first bone
// that is moved at all. -> 1 columns, 0 rows.
static int AL_IsColumn(const float *mats, uint32_t nb) {
    for (uint32_t b = 0; b < nb; b++) {
        const float *m = mats + b * 16;
        float c = fabsf(m[3]) + fabsf(m[7]) + fabsf(m[11]), r = fabsf(m[12]) + fabsf(m[13]) + fabsf(m[14]);
        if (c > 1e-4f || r > 1e-4f) {
            return c > r;
        }
    }
    return 0;
}

// Places the set's bones (list from AL_BoneSet, parents first) in `mats` (the game's matrices, 16 floats a bone)
// from sequence seq at ms; weight 0-1 blends with what the game put there. The set root's parent keeps the game's.
static void AL_Apply(const uint8_t *data, float *mats, const uint16_t *set, int n, int seq, uint32_t start, uint32_t ms,
                     float weight) {
    const uint8_t *bones = AL_Ptr(data, AL_U32(data + 0x38));
    uint32_t nb = AL_U32(data + 0x34);
    uint32_t ng = AL_U32(data + 0x14);
    const uint8_t *g = AL_Ptr(data, AL_U32(data + 0x18));
    uint32_t loops[64] = { 0 };
    for (uint32_t i = 0; g && i < ng && i < 64; i++) {
        loops[i] = AL_U32(g + i * 4);
    }
    // ours (row vectors) per bone of the set, so children build on their parent's new matrix
    static float mine[AL_MAX_BONES][16];
    static uint8_t have[AL_MAX_BONES];
    memset(have, 0, sizeof have);
    int col = AL_IsColumn(mats, nb);
    for (int k = 0; k < n; k++) {
        uint32_t b = set[k];
        if (b >= nb) {
            continue;
        }
        float local[16], parent[16];
        AL_Local(data, bones + b * AL_BONE_SIZE, seq, start, ms, loops, ng < 64 ? ng : 64, local);
        int p = AL_Parent(bones, b);
        if (p >= 0 && (uint32_t)p < nb && have[p]) {
            memcpy(parent, mine[p], sizeof parent);
        } else if (p >= 0 && (uint32_t)p < nb) {
            float *gm = mats + p * 16;
            if (col) {
                AL_Transpose(gm, parent);
            } else {
                memcpy(parent, gm, sizeof parent);
            }
        } else {
            continue; // a root bone: its placement isn't ours to know, leave it
        }
        AL_Mul(local, parent, mine[b]);
        have[b] = 1;
    }
    for (int k = 0; k < n; k++) {
        uint32_t b = set[k];
        if (b >= nb || !have[b]) {
            continue;
        }
        float *gm = mats + b * 16, out[16];
        if (col) {
            AL_Transpose(mine[b], out);
        } else {
            memcpy(out, mine[b], sizeof out);
        }
        if (weight >= 0.999f) {
            memcpy(gm, out, sizeof out);
        } else {
            for (int i = 0; i < 16; i++) {
                gm[i] += (out[i] - gm[i]) * weight;
            }
        }
    }
}
