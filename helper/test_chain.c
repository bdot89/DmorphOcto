// Chain physics checks (v44): runs ChainSim.h, the code DmorphHelper uses, on made-up weapons.
//   PATH=/c/Users/bdot1/tools/winlibs/mingw32/bin:$PATH gcc -O2 -msse2 -mfpmath=sse -o test_chain.exe helper/test_chain.c && ./test_chain.exe
#include <stdio.h>
#include "ChainSim.h"

static int fails = 0, oks = 0;
static void Check(int ok, const char *what) {
    if (ok) {
        oks++;
    } else {
        fails++;
        printf("FAIL %s\n", what);
    }
}

// a chain of n links lying along +x from the origin (the weapon held level), link length L
static void Rest(int n, float L, float ox, float oy, float oz, float a[][3]) {
    for (int k = 0; k <= n; k++) {
        a[k][0] = ox + k * L;
        a[k][1] = oy;
        a[k][2] = oz;
    }
}
static int Finite(Chain *c, int n) {
    for (int k = 0; k <= n; k++) {
        for (int i = 0; i < 3; i++) {
            if (!(c->x[k][i] == c->x[k][i]) || fabsf(c->x[k][i]) > 1e4f) {
                return 0;
            }
        }
    }
    return 1;
}
static float LenErr(Chain *c, int n, float L) {
    float worst = 0;
    for (int k = 0; k < n; k++) {
        float d[3] = { c->x[k + 1][0] - c->x[k][0], c->x[k + 1][1] - c->x[k][1], c->x[k + 1][2] - c->x[k][2] };
        float e = fabsf(V3Len(d) - L) / L;
        worst = e > worst ? e : worst;
    }
    return worst;
}
// angle (deg) of link k below the level line
static float Droop(Chain *c, int k) {
    float d[3] = { c->x[k + 1][0] - c->x[k][0], c->x[k + 1][1] - c->x[k][1], c->x[k + 1][2] - c->x[k][2] };
    return -asinf(d[2] / V3Len(d)) * 57.29578f;
}
// run seconds at fps; the root moves by vel (units/s) while moving > 0
static void Run(Chain *c, int n, float L, float secs, float fps, float vy, float moving, float *root) {
    float g[3] = { 0, 0, -1 }, len[CHAIN_LEN], a[CHAIN_LEN + 1][3], rest[CHAIN_LEN + 1][3];
    for (int k = 0; k < n; k++) {
        len[k] = L;
    }
    float dt = 1.0f / fps, t = 0;
    for (; t < secs; t += dt) {
        if (t < moving) {
            root[1] += vy * dt;
        }
        Rest(n, L, root[0], root[1], root[2], a);
        memcpy(rest, a, sizeof rest);
        ChainSim(c, n, a, len, rest, g, dt);
        memcpy(c->anchor, a[0], sizeof c->anchor);
    }
}
static void Start(Chain *c, int n, float L, const char *marker) {
    memset(c, 0, sizeof *c);
    c->n = n;
    const char *e = ChainParams(marker, c);
    if (*e != '\0' && *e != ' ' && *e != ';') {
        printf("FAIL marker left over: %s\n", e);
        fails++;
    }
    float a[CHAIN_LEN + 1][3];
    Rest(n, L, 0, 0, 0, a);
    memcpy(c->x, a, sizeof c->x);
    memcpy(c->px, a, sizeof c->px);
    memcpy(c->anchor, a[0], sizeof c->anchor);
}

int main(void) {
    Chain c;
    float root[3];
    char buf[160];

    // 1. parsing
    Start(&c, 3, 0.1f, "/s,30,45,1,0.7,5,1,1.1,5");
    Check(!c.weld && fabsf(c.c1 - 0.5236f) < 1e-3f && fabsf(c.c2 - 0.7854f) < 1e-3f && c.ld == 5 && c.hd == 1 && fabsf(c.hg - 1.1f) < 1e-4f && c.hm == 5, "parse Scaleshard");
    Start(&c, 3, 0.1f, "/w,30,30,5,0.75,1,1,1,0.33");
    Check(c.weld && c.hz == 5 && fabsf(c.dr - 0.75f) < 1e-4f && fabsf(c.hm - 0.33f) < 1e-4f, "parse weld");
    Start(&c, 3, 0.1f, "");
    Check(!c.weld && fabsf(c.c1 - 1.92f) < 1e-4f && c.ld == 1.6f, "no params = v42");
    Start(&c, 3, 0.1f, "/s,999,-5,99,9,99,-1,9,0.01");
    Check(c.c1 <= 3.1416f && c.c2 >= 0.017f && c.hz == 30 && c.dr == 5 && c.ld == 20 && c.hd == 0 && c.hg == 3 && c.hm == 0.2f, "clamped");
    Start(&c, 3, 0.1f, "/x,1,2");
    Check(!c.weld && c.c1 == 1.92f, "unknown kind ignored");

    // 2. Scaleshard: 8 links of 0.09, held level, 60 fps then 25 fps
    float fpsList[] = { 60, 25, 144 };
    for (int f = 0; f < 3; f++) {
        root[0] = root[1] = root[2] = 0;
        Start(&c, 8, 0.09f, "/s,30,45,1,0.7,5,1,1.1,5");
        Run(&c, 8, 0.09f, 4, fpsList[f], 0, 0, root);
        snprintf(buf, sizeof buf, "Scaleshard %.0f fps finite", fpsList[f]);
        Check(Finite(&c, 8), buf);
        snprintf(buf, sizeof buf, "Scaleshard %.0f fps lengths (%.3f)", fpsList[f], LenErr(&c, 8, 0.09f));
        Check(LenErr(&c, 8, 0.09f) < 0.01f, buf);
        snprintf(buf, sizeof buf, "Scaleshard %.0f fps first link droops to its 30 deg cone (%.1f)", fpsList[f], Droop(&c, 0));
        Check(Droop(&c, 0) > 25 && Droop(&c, 0) < 31, buf);
        snprintf(buf, sizeof buf, "Scaleshard %.0f fps head hangs low (%.2f)", fpsList[f], c.x[8][2]);
        Check(c.x[8][2] < -0.3f, buf);
        // still after 4 s: speed of the head small
        float v = V3Len((float[3]){ c.x[8][0] - c.px[8][0], c.x[8][1] - c.px[8][1], c.x[8][2] - c.px[8][2] });
        snprintf(buf, sizeof buf, "Scaleshard %.0f fps settles (%.4f)", fpsList[f], v);
        Check(v < 0.005f, buf);
    }
    // a run sideways: the chain trails behind, then swings back
    root[0] = root[1] = root[2] = 0;
    Start(&c, 8, 0.09f, "/s,30,45,1,0.7,5,1,1.1,5");
    Run(&c, 8, 0.09f, 2, 60, 0, 0, root);
    Run(&c, 8, 0.09f, 0.4f, 60, 7, 0.4f, root);
    snprintf(buf, sizeof buf, "running drags the head behind (%.3f)", c.x[8][1] - root[1]);
    Check(c.x[8][1] - root[1] < -0.02f && Finite(&c, 8), buf);
    Run(&c, 8, 0.09f, 4, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "and it settles again (%.3f)", c.x[8][1] - root[1]);
    Check(fabsf(c.x[8][1] - root[1]) < 0.02f && LenErr(&c, 8, 0.09f) < 0.01f, buf);

    // 3. weld: 2 links, 5 Hz, damping 0.75 -> keeps its shape, sags a little
    root[0] = root[1] = root[2] = 0;
    Start(&c, 2, 0.1f, "/w,30,30,5,0.75,1,1,1,0.33");
    Run(&c, 2, 0.1f, 3, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "weld keeps its shape (droop %.1f / %.1f deg)", Droop(&c, 0), Droop(&c, 1));
    Check(Droop(&c, 0) < 8 && Droop(&c, 1) < 12 && Finite(&c, 2), buf);
    Run(&c, 2, 0.1f, 0.2f, 60, 6, 0.2f, root);
    float off = c.x[2][1] - root[1];
    Run(&c, 2, 0.1f, 1.5f, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "weld bends on a jolt (%.3f) and springs back (%.3f)", off, c.x[2][1] - root[1]);
    Check(off < -0.003f && fabsf(c.x[2][1] - root[1]) < 0.003f, buf);
    // stiff weld (15 Hz, MoP buckle) at 25 fps stays stable
    root[0] = root[1] = root[2] = 0;
    Start(&c, 2, 0.05f, "/w,30,30,15,0.5,1,1,1,1");
    Run(&c, 2, 0.05f, 3, 25, 0, 0, root);
    Check(Finite(&c, 2) && Droop(&c, 1) < 5, "15 Hz weld at 25 fps stable");

    // v49: links without weight float, a chain with the spring on its first joint only keeps that one up and hangs from it
    root[0] = root[1] = root[2] = 0;
    Start(&c, 2, 0.1f, "/s,45,45,0,0,1,1,0,1,0");
    Run(&c, 2, 0.1f, 5, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "no weight: stays where it is (%.2f / %.2f deg)", Droop(&c, 0), Droop(&c, 1));
    Check(Droop(&c, 0) < 0.5f && Droop(&c, 1) < 0.5f && Finite(&c, 2), buf);
    Start(&c, 2, 0.1f, "/s,45,45,0,0,1,1,1,1");
    Run(&c, 2, 0.1f, 5, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "no spring, made level: falls to both its limits (%.1f / %.1f deg)", Droop(&c, 0), Droop(&c, 1));
    Check(fabsf(Droop(&c, 0) - 45) < 2 && Droop(&c, 1) > 80 && Finite(&c, 2), buf);
    Start(&c, 2, 0.1f, "/w,60,60,8,1,1,1,1,1,1,1");
    Run(&c, 2, 0.1f, 5, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "spring on the first joint only (%.1f / %.1f deg)", Droop(&c, 0), Droop(&c, 1));
    Check(Droop(&c, 0) < 12 && Droop(&c, 1) > 50 && Finite(&c, 2), buf);

    // 4. old marker (v42 rope): hangs nearly straight down past 110 deg? no: first link within 110 of level = hangs down
    root[0] = root[1] = root[2] = 0;
    Start(&c, 4, 0.1f, "");
    Run(&c, 4, 0.1f, 5, 60, 0, 0, root);
    snprintf(buf, sizeof buf, "v42 rope hangs straight down (%.1f deg)", Droop(&c, 0));
    Check(Droop(&c, 0) > 80 && Finite(&c, 4) && LenErr(&c, 4, 0.1f) < 0.01f, buf);

    printf("%d ok, %d failed\n", oks, fails);
    return fails ? 1 : 0;
}
