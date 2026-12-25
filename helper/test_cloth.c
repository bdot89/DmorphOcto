// Swinging armour checks (v49): runs ChainPose.h, the code DmorphHelper uses, on a made-up wearer: waist, two legs and
// a five-link loincloth in front.
//   PATH=/c/Users/bdot1/tools/winlibs/mingw32/bin:$PATH gcc -O2 -o test_cloth.exe helper/test_cloth.c && ./test_cloth.exe
#include <stdio.h>
#include <stdlib.h>
#include "ChainSim.h"
#include "ChainPose.h"
static int fails = 0, oks = 0;
static void Check(int ok, const char *what) {
    if (ok) {
        oks++;
    } else {
        fails++;
        printf("FAIL %s\n", what);
    }
}
#define NB 13 // 0 waist, 1-3 left hip knee ankle, 4-6 right, 7 spare body bone, 8-12 cloth
static uint8_t bones[NB * 108];
static float mats[NB * 16];
#define PIV(b) ((float *)(bones + (b) * 108 + 96))
#define PAR(b) (*(int16_t *)(bones + (b) * 108 + 8))
#define MAT(b) (mats + (b) * 16)
static void Bone(int b, int par, float x, float y, float z) {
    PAR(b) = (int16_t)par;
    PIV(b)[0] = x;
    PIV(b)[1] = y;
    PIV(b)[2] = z;
}
// model -> scene: size s, turned `yaw` about up, waist at (px,py,pz); a leg bone also turns `pitch` about its hip or knee.
static void Set(int b, const float M[9], const float T[3]) { // M: rows applied to columns, o = M v + T
    float ax[3];
    for (int a = 0; a < 3; a++) {
        for (int i = 0; i < 3; i++) {
            ax[i] = M[3 * i + a];
        }
        ChainSetAxis(MAT(b), a, ax);
    }
    ChainSetAxis(MAT(b), 3, T);
    MAT(b)[15] = 1;
}
static void World(float s, float yaw, const float *pos, float pitchL, float pitchR) {
    float c = cosf(yaw), n = sinf(yaw), B[9] = { s * c, -s * n, 0, s * n, s * c, 0, 0, 0, s };
    memset(mats, 0, sizeof mats);
    Set(0, B, pos);
    Set(7, B, pos);
    for (int leg = 0; leg < 2; leg++) {
        float p = leg ? pitchR : pitchL, cp = cosf(p), sp = sinf(p); // turn about y: +x leg forward for p > 0
        float P[9] = { cp, 0, -sp, 0, 1, 0, sp, 0, cp }, M[9], T[3], *h = PIV(1 + 3 * leg);
        for (int i = 0; i < 3; i++) {
            for (int j = 0; j < 3; j++) {
                M[3 * i + j] = B[3 * i] * P[j] + B[3 * i + 1] * P[3 + j] + B[3 * i + 2] * P[6 + j];
            }
        }
        for (int i = 0; i < 3; i++) {
            T[i] = pos[i] + B[3 * i] * h[0] + B[3 * i + 1] * h[1] + B[3 * i + 2] * h[2] - M[3 * i] * h[0] - M[3 * i + 1] * h[1] -
                   M[3 * i + 2] * h[2];
        }
        for (int k = 0; k < 3; k++) {
            Set(1 + 3 * leg + k, M, T);
        }
    }
}
static int Bad(void) {
    for (int i = 0; i < NB * 16; i++) {
        if (!(mats[i] == mats[i]) || fabsf(mats[i]) > 1e5f) {
            return 1;
        }
    }
    return 0;
}
// how far ahead of the thigh/shin line (model units) the cloth's middle is, least over its points
static float Ahead(Chain *c, float s, float yaw) {
    float f[3] = { cosf(yaw), sinf(yaw), 0 }, worst = 1e9f;
    for (int k = 1; k <= c->n; k++) {
        for (int l = 1; l <= 4; l += 3) {
            for (int part = 0; part < 2; part++) {
                float a[3], b[3];
                ChainPoint(MAT(l + part), PIV(l + part), a);
                ChainPoint(MAT(l + part + 1), PIV(l + part + 1), b);
                float t = (c->x[k][2] - a[2]) / (b[2] - a[2]);
                if (t < 0 || t > 1) {
                    continue;
                }
                float d = 0;
                for (int i = 0; i < 2; i++) {
                    d += (c->x[k][i] - a[i] - (b[i] - a[i]) * t) * f[i];
                }
                worst = d / s < worst ? d / s : worst;
            }
        }
    }
    return worst;
}
static void Body(int row) {
    g_chainRowVec = row;
    memset(bones, 0, sizeof bones);
    Bone(0, -1, 0, 0, 1.0f);
    for (int l = 0; l < 2; l++) {
        float y = l ? -0.1f : 0.1f;
        Bone(1 + 3 * l, 0, 0, y, 0.95f);
        Bone(2 + 3 * l, 1 + 3 * l, 0, y, 0.5f);
        Bone(3 + 3 * l, 2 + 3 * l, 0, y, 0.08f);
    }
    Bone(7, 0, 0, 0, 1.4f);
    for (int k = 0; k < 5; k++) {
        Bone(8 + k, k ? 7 + k : 0, 0.18f, 0, 0.92f - 0.12f * k);
    }
}
static void Start(Chain *c) {
    memset(c, 0, sizeof *c);
    c->n = 5;
    for (int k = 0; k < 5; k++) {
        c->bone[k] = (uint16_t)(8 + k);
    }
    c->tip[0] = 0.18f;
    c->tip[2] = 0.32f;
    ChainParams("/s,55,28,0,0,2.2,1.8,1,1", c);
}
int main(void) {
    ChainLeg leg[2];
    const char *e = ChainLegParse("!1,2,3,0.11,0.08!4,5,6,0.11,0.08;", NB, &leg[0]);
    Check(e && *e == '!', "first leg read");
    e = e ? ChainLegParse(e, NB, &leg[1]) : NULL;
    Check(e && *e == ';' && leg[1].bone[2] == 6 && fabsf(leg[1].r[1] - 0.08f) < 1e-4f, "second leg read");
    Check(ChainLegParse("!1,2,99,0.1,0.1;", NB, &leg[0]) == NULL, "bone that is not there refused");
    Check(ChainLegParse("!1,2;", NB, &leg[0]) == NULL, "short leg refused");
    ChainLegParse("!1,2,3,0.11,0.08;", NB, &leg[0]);
    float end[2][3];
    for (int row = 0; row < 2; row++) {
        for (int fpsi = 0; fpsi < 4; fpsi++) {
            float fps = (float[]){ 20, 60, 144, 400 }[fpsi], s = fpsi == 1 ? 1.3f : 1.0f, dt = 1 / fps;
            Chain c;
            Body(row);
            Start(&c);
            float pos[3] = { 50, 20, 5 }, g[3] = { 0, 0, -1 }, yaw = 0.7f;
            // standing: hangs as made
            for (float t = 0; t < 3; t += dt) {
                World(s, yaw, pos, 0, 0);
                ChainFollow(bones, mats, 8, NB);
                ChainDown(MAT(0), g);
                ChainPose(&c, 1, bones, mats, NB, g, dt, t == 0, 0, leg, 2);
            }
            float tip[3], want[3];
            ChainPoint(MAT(12), c.tip, tip);
            ChainPoint(MAT(0), c.tip, want);
            float off[3] = { tip[0] - want[0], tip[1] - want[1], tip[2] - want[2] };
            Check(V3Len(off) < 0.02f * s, "standing still: cloth hangs as made");
            // running: legs swing 50 degrees, wearer moves; cloth never behind either leg's line, links keep their length
            float worst = 1e9f, stretch = 0, most = 0;
            for (float t = 0; t < 6; t += dt) {
                float p = 0.87f * sinf(t * 9);
                pos[0] += 7 * dt * cosf(yaw);
                pos[1] += 7 * dt * sinf(yaw);
                World(s, yaw, pos, p, -p);
                ChainFollow(bones, mats, 8, NB);
                ChainPose(&c, 1, bones, mats, NB, g, dt, 0, 0, leg, 2);
                float w = Ahead(&c, s, yaw);
                worst = w < worst ? w : worst;
                for (int k = 0; k < 5; k++) {
                    float d[3] = { c.x[k + 1][0] - c.x[k][0], c.x[k + 1][1] - c.x[k][1], c.x[k + 1][2] - c.x[k][2] };
                    float er = fabsf(V3Len(d) - 0.12f * s);
                    stretch = er > stretch ? er : stretch;
                }
                float d[3] = { c.x[5][0] - c.x[0][0], c.x[5][1] - c.x[0][1], 0 };
                most = V3Len(d) > most ? V3Len(d) : most;
                // the second call of a frame puts the very same swing back
                if (fpsi == 1) {
                    float keep[NB * 16];
                    memcpy(keep, mats, sizeof keep);
                    World(s, yaw, pos, p, -p);
                    ChainFollow(bones, mats, 8, NB);
                    ChainPose(&c, 1, bones, mats, NB, g, 0.0001f, 0, 1, leg, 2);
                    float df = 0;
                    for (int i = 0; i < NB * 16; i++) {
                        df = fabsf(mats[i] - keep[i]) > df ? fabsf(mats[i] - keep[i]) : df;
                    }
                    if (df > 1e-3f) {
                        Check(0, "second call in a frame gives the same swing");
                        break;
                    }
                }
            }
            printf("row %d, %3.0f fps: least ahead of a leg %.3f, stretch %.5f, tip out %.2f\n", row, fps, worst, stretch, most);
            Check(worst > 0.03f, "running: cloth stays in front of the legs");
            Check(stretch < 0.002f * s, "links keep their length");
            Check(most > 0.05f, "it does swing");
            Check(!Bad(), "numbers stay sane");
            // rough: turns, teleports, a freeze
            srand(7);
            for (int i = 0; i < 3000; i++) {
                if (i % 200 == 0) {
                    pos[0] += (float)(rand() % 100);
                    yaw += 3;
                }
                pos[2] += (rand() % 100 - 50) * 0.02f;
                World(s, yaw, pos, 1.5f, -1.5f);
                ChainFollow(bones, mats, 8, NB);
                ChainPose(&c, 1, bones, mats, NB, g, i % 50 ? dt : 0.4f, 0, 0, leg, 2);
            }
            Check(!Bad(), "numbers stay sane when thrown about");
            if (fpsi == 1) {
                memcpy(end[row], c.x[5], sizeof end[row]);
            }
        }
    }
    float d[3] = { end[0][0] - end[1][0], end[0][1] - end[1][1], end[0][2] - end[1][2] };
    Check(V3Len(d) < 0.05f, "both matrix layouts swing alike");
    // a curl (each link turned 60 degrees from the last) on a spring keeps its shape; a chain that hangs from another's end
    // stays joined to it, whichever comes first in the marker
    Body(1);
    Bone(8, 0, 0.1f, 0, 1.2f);
    Bone(9, 8, 0.2f, 0, 1.3f);
    Bone(10, 9, 0.3f, 0, 1.25f);
    Bone(11, 10, 0.3f, 0, 1.12f);
    Bone(12, 11, 0.3f, 0, 1.0f);
    Chain two[CHAIN_MAX];
    ChainLeg none[2];
    int count = 0, legs = 0;
    memset(two, 0, sizeof two);
    ChainParse("DMCHAIN 11,12@0.3,0,0.9/s,60,60,0,0,1,1,1,1 8,9,10@0.3,0,1.12/w,30,30,3,0.7,1,1,1,1;", NB, two, &count, none, &legs);
    Check(count == 2 && two[0].bone[0] == 8 && two[1].bone[0] == 11, "parent chain is put first");
    float at[3] = { 5, 5, 5 }, down[3] = { 0, 0, -1 }, gap = 0, bend = 0;
    for (int f = 0; f < 600; f++) {
        at[0] += f > 300 ? 0.1f : 0;
        World(1, 0, at, 0, 0);
        ChainFollow(bones, mats, 8, NB);
        ChainPose(two, 2, bones, mats, NB, down, 1.0f / 60, f == 0, 0, NULL, 0);
        float p[3], q[3];
        ChainPoint(MAT(10), PIV(11), p);
        ChainPoint(MAT(11), PIV(11), q);
        float e[3] = { p[0] - q[0], p[1] - q[1], p[2] - q[2] };
        gap = V3Len(e) > gap ? V3Len(e) : gap;
        if (f == 299) {
            ChainPoint(MAT(0), PIV(11), q);
            float h[3] = { p[0] - q[0], p[1] - q[1], p[2] - q[2] };
            bend = V3Len(h);
        }
    }
    printf("curl moved %.3f at rest, gap to the hanging chain %.5f\n", bend, gap);
    Check(bend < 0.09f, "a curl keeps its shape at rest"); // a 3 Hz spring gives 10 / (2 pi 3)^2 = 0.028 a link, three links
    Check(gap < 0.001f, "a chain on a chain stays joined");
    // the loincloth rule: bone 7 carries a cloth 4 cm behind the chain and swings it up to level and back; both matrix layouts, four frame rates
    for (int row = 0; row < 2; row++) {
        for (int fpsi = 0; fpsi < 4; fpsi++) {
            float fps = (float[]){ 20, 60, 144, 400 }[fpsi], dt = 1 / fps, deep = 0, stretch = 0, whip = 0, bare = 0, still = 0, p[3] = { 3, 4, 5 }, g[3] = { 0, 0, -1 };
            int mad = 0;
            static Chain c[CHAIN_MAX];
            Body(row);
            Chain free;
            int fl = 0;
            memset(c, 0, sizeof c);
            ChainParse("DMCHAIN 8,9,10,11,12@0.18,0,0.32/s,55,28,0,0,2.2,1.8,1,1^7,7,7,1,0,0.03^7,7,7,1,0,0.03^7,7,7,1,0,0.03^7,7,7,1,0,0.03^7,7,7,1,0,0.03!1,2,3,0.11,0.08!4,5,6,0.11,0.08;", NB, c, &count, leg, &fl);
            Check(count == 1 && fl == 2 && c[0].flapN == 5 && c[0].flap[4].b[0] == 7 && fabsf(c[0].flap[4].room - 0.03f) < 1e-5f && c[0].n == 5, "loincloth marks read");
            free = c[0];
            free.flapN = 0;
            for (int f = 0; f < (int)(8 * fps); f++) {
                float t = (float)f * dt, up = t < 2 ? 0 : 1.4f * fabsf(sinf((t - 2) * 5)), was[6][3];
                p[0] += t < 2 ? 0 : 7 * dt;
                World(1, 0, p, 0, 0);
                float cp = cosf(up), sp = sinf(up), P[9] = { cp, 0, -sp, 0, 1, 0, sp, 0, cp }, T[3] = { p[0] + 0.14f - cp * 0.14f + sp * 0.92f, p[1], p[2] + 0.92f - sp * 0.14f - cp * 0.92f };
                Set(7, P, T);
                ChainFollow(bones, mats, 8, NB);
                float keep[NB * 16];
                memcpy(keep, mats, sizeof keep);
                memcpy(was, c[0].x, sizeof was);
                ChainPose(c, 1, bones, mats, NB, g, dt, f == 0, 0, leg, 2);
                mad |= Bad();
                for (int k = 1; k <= 5; k++) {
                    float n[3], d[3], e[3], in = ChainFlap(bones, keep, &c[0], k, c[0].x[k], n);
                    deep = in > deep ? in : deep;
                    for (int i = 0; i < 3; i++) {
                        d[i] = c[0].x[k][i] - c[0].x[k - 1][i];
                        e[i] = was[k][i] - was[k - 1][i];
                    }
                    float er = fabsf(V3Len(d) - 0.12f), co = V3Dot(d, e) / (V3Len(d) * V3Len(e));
                    stretch = er > stretch ? er : stretch;
                    co = f ? acosf(co > 1 ? 1 : co < -1 ? -1 : co) : 0;
                    whip = co > whip ? co : whip;
                }
                if (t > 1.8f && t < 2) {
                    float q[3], h[3];
                    ChainPoint(keep, c[0].tip, q);
                    for (int i = 0; i < 3; i++) {
                        h[i] = q[i] - c[0].x[5][i];
                    }
                    still = V3Len(h);
                }
                memcpy(mats, keep, sizeof keep);
                ChainPose(&free, 1, bones, mats, NB, g, dt, f == 0, 0, leg, 2);
                c[0].flapN = 5;
                Chain look = free;
                look.flapN = 5;
                for (int k = 1; k <= 5; k++) {
                    float n[3], in = ChainFlap(bones, keep, &look, k, free.x[k], n);
                    bare = in > bare ? in : bare;
                }
            }
            printf("loincloth row %d, %3.0f fps: deepest %.4f (without the rule %.3f), stretch %.6f, fastest %.1f rad/s, still %.3f\n", row, fps, deep, bare, stretch, whip * fps, still);
            Check(!mad, "numbers stay sane on the loincloth");
            Check(deep < 0.02f && bare > 0.05f, "the chain stays in front of the loincloth");
            Check(stretch < 1e-4f, "links keep their length on the cloth");
            Check(still < 0.02f, "standing still the cloth does not move the chain");
        }
    }
    printf("%d checks ok, %d failed\n", oks, fails);
    return fails != 0;
}
