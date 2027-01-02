// Our armour on HD bodies: the helper's sums against plain arithmetic, both matrix layouts; every map inside its skeleton.
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "HdBody.h"
static int g_n, g_bad;
#define OK(c, s) do { g_n++; if (!(c)) { g_bad++; printf("FAIL  %s\n", s); } } while (0)
static float rnd(void) { static unsigned s = 7; s = s * 1103515245u + 12345u; return (float)(s >> 16 & 1023) / 512 - 1; }
int main(void) {
    static float src[300 * 16], row[300 * 16], col[300 * 16], srcT[300 * 16];
    for (unsigned b = 0; b < sizeof HD_BODIES / sizeof HD_BODIES[0]; b++) {
        const HdBody *h = &HD_BODIES[b];
        OK(HdBodyFind(h->points, h->bones) == h, "a body is found by its counts, no two alike");
        for (uint32_t i = 0; i < h->bones; i++) for (int k = 0; k < 16; k++) src[i * 16 + k] = k % 4 == 3 ? k == 15 : rnd();
        for (uint32_t i = 0; i < h->bones; i++) for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) srcT[i * 16 + c * 4 + r] = src[i * 16 + r * 4 + c];
        OK(HdBodyFollow(h, row, 300, src, 1) == h->own && HdBodyFollow(h, col, h->own, srcT, 0) == h->own, "every own bone set");
        int ok = 1, same = 1;
        for (int i = 0; i < h->own; i++) {
            ok &= h->map[i] < h->bones;
            float p[3] = { rnd(), rnd(), rnd() }, q[3], a[3], e[3]; const float *t = h->turn + i * 12, *m = src + h->map[i] * 16, *o = row + i * 16;
            for (int c = 0; c < 3; c++) q[c] = p[0] * t[c] + p[1] * t[3 + c] + p[2] * t[6 + c] + t[9 + c];
            for (int c = 0; c < 3; c++) { a[c] = q[0] * m[c] + q[1] * m[4 + c] + q[2] * m[8 + c] + m[12 + c]; e[c] = p[0] * o[c] + p[1] * o[4 + c] + p[2] * o[8 + c] + o[12 + c]; ok &= fabsf(a[c] - e[c]) < 1e-3f; }
            for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) same &= fabsf(row[i * 16 + r * 4 + c] - col[i * 16 + c * 4 + r]) < 1e-4f;
            float d = t[0] * (t[4] * t[8] - t[5] * t[7]) - t[1] * (t[3] * t[8] - t[5] * t[6]) + t[2] * (t[3] * t[7] - t[4] * t[6]);
            ok &= d > .6f && d < 1.6f; // never turned inside out, never more than 15% thicker or thinner
        }
        OK(ok, "first our turn, then their bone"); OK(same, "both matrix layouts give the same");
    }
    OK(!HdBodyFind(4675, 138), "DMorph's own human keeps the plain copy"); OK(!HdBodyFind(0, 0), "nothing is found for nothing");
    float big[32 * 16]; memset(big, 0, sizeof big); big[5 * 16] = 9; OK(HdBodyFollow(&HD_BODIES[0], big, 5, src, 1) == 5 && big[5 * 16] == 9, "a smaller piece: nothing written past its bones");
    printf("%d of %d passed\n", g_n - g_bad, g_n); return g_bad != 0;
}
