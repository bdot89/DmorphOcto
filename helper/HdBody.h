// DMorph's 3D armour on the HD bodies (1 Jan 2027, user: "we need to make sure our armour works on them too").
// A piece is built on DMorph's body and takes its bones by number; the HD pack's bodies have other skeletons, stored in
// another rest pose. HdBodyData.h (made by tools/hdbones.js) says for every DMorph bone which HD bone moves the same skin
// and how to get from our rest pose to theirs: piece bone = turn * HD bone. A body is known by its point and bone count,
// so a body that isn't in the list (DMorph's own, the game's own) keeps the plain copy.
#ifndef HDBODY_H
#define HDBODY_H
#include <stdint.h>
#include <emmintrin.h>
typedef struct {
    uint32_t points, bones; // the HD body
    uint16_t own;           // bones of DMorph's body
    const uint16_t *map;    // per DMorph bone: the HD bone
    const float *turn;      // per DMorph bone: 4 rows of 3 (turn with size, then place)
} HdBody;
#include "HdBodyData.h"
static const HdBody *HdBodyFind(uint32_t points, uint32_t bones) {
    for (unsigned i = 0; i < sizeof HD_BODIES / sizeof HD_BODIES[0]; i++) {
        if (HD_BODIES[i].points == points && HD_BODIES[i].bones == bones) {
            return &HD_BODIES[i];
        }
    }
    return 0;
}
// out = t * m. rowVec: the game's matrices hold the place in the last row (1) or the last column (0).
static void HdBodyTurn(float *out, const float *t, const float *m, int rowVec) {
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            float s = 0;
            for (int k = 0; k < 3; k++) {
                s += t[r * 3 + k] * (rowVec ? m[k * 4 + c] : m[c * 4 + k]);
            }
            if (r == 3) {
                s += rowVec ? m[12 + c] : m[c * 4 + 3];
            }
            out[rowVec ? r * 4 + c : c * 4 + r] = s;
        }
    }
}
// The same four numbers at a time (2 Jan 2027: a raid in 3D armour asks for 20,000 of these a frame).
__attribute__((target("sse2"), force_align_arg_pointer, noinline))
static void HdBodyTurns(const HdBody *b, float *dst, uint32_t n, const float *src) {
    for (uint32_t i = 0; i < n; i++) {
        const float *t = b->turn + i * 12, *m = src + b->map[i] * 16;
        float *out = dst + i * 16;
        __m128 x = _mm_loadu_ps(m), y = _mm_loadu_ps(m + 4), z = _mm_loadu_ps(m + 8), p = _mm_loadu_ps(m + 12);
        for (int r = 0; r < 4; r++) {
            __m128 s = _mm_add_ps(_mm_add_ps(_mm_mul_ps(_mm_set1_ps(t[r * 3]), x), _mm_mul_ps(_mm_set1_ps(t[r * 3 + 1]), y)),
                                  _mm_mul_ps(_mm_set1_ps(t[r * 3 + 2]), z));
            _mm_storeu_ps(out + r * 4, r == 3 ? _mm_add_ps(s, p) : s);
        }
    }
}
// The first bones of a piece follow the body it hangs on. -> how many were set.
static uint32_t HdBodyFollow(const HdBody *b, float *dst, uint32_t n, const float *src, int rowVec) {
    uint32_t i;
    if (rowVec == 1) {
        i = n < b->own ? n : b->own;
        HdBodyTurns(b, dst, i, src);
        return i;
    }
    for (i = 0; i < n && i < b->own; i++) {
        HdBodyTurn(dst + i * 16, b->turn + i * 12, src + b->map[i] * 16, rowVec);
    }
    return i;
}
#endif
