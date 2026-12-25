// gcc -std=gnu11 -O2 test_place.c -o t && ./t [<list of: model<TAB>name with a mark<TAB>what wowport made of it>]
#include <stdio.h>
#include <stdlib.h>
#include "ModelPlace.h"
static int fails, oks;
static void Say(int good, const char *what) { if (good) oks++; else { printf("FAIL %s\n", what); fails++; } }
static uint8_t *Load(const char *f, uint32_t *n) { FILE *h = fopen(f, "rb"); if (!h) return NULL; fseek(h, 0, 2); *n = ftell(h); rewind(h); uint8_t *b = malloc(*n); if (fread(b, 1, *n, h) != *n) *n = 0; fclose(h); return b; }
int main(int c, char **a) {
    char o[260]; float p[8];
    Say(PlaceStrip("s\\w_1~=0k90hzzzhzzzhzzzhzzzhzzzhzzz.m2", o, 260, p) && !strcmp(o, "s\\w_1.m2") && fabs(p[0] - 1) < 0.001 && fabs(p[1]) < 0.001 && p[7] > 0.99, "mark");
    Say(!PlaceStrip("s\\w_1~=0k90hzzzhzzzhzzzhzzzhzzzhzz.m2", o, 260, p), "one sign short");
    Say(!PlaceStrip("s\\w_1~=0k90hzzzhzzzhzzzhzzzhzzzhzzza.m2", o, 260, p), "one sign long");
    Say(!PlaceStrip("s\\w_1~=0k90hzzzhzzzhzzzhzzzhzzzhz!z.m2", o, 260, p), "wrong sign");
    Say(!PlaceStrip("s\\w_1~ab.m2", o, 260, p) && !PlaceStrip("", o, 260, p) && !PlaceStrip("~=", o, 260, p), "none");
    uint8_t z[0x150] = { 0 }; memset(z + 0x34, 0xEE, 8); memset(z + 0x44, 0x7F, 8); PlaceStrip("w~=0k90hzzzhzzzhzzzhzzzhzzzhzzz", o, 260, p); PlaceModel(z, sizeof z, 0, p); Say(z[0x34] == 0xEE, "broken file");
    FILE *l = c > 1 ? fopen(a[1], "r") : NULL; char s[1200]; double worst = 0;
    while (l && fgets(s, sizeof s, l)) {
        char *f = strtok(s, "\t\r\n"), *nm = strtok(NULL, "\t\r\n"), *w = strtok(NULL, "\t\r\n"); uint32_t n1, n2; uint8_t *b = Load(f, &n1), *t = Load(w, &n2);
        if (!b || !t || n1 != n2 || !PlaceStrip(nm, o, 260, p)) { Say(0, nm); continue; }
        uint8_t *whole = malloc(n1); memcpy(whole, b, n1); PlaceModel(b, n1, 0, p); int bad = 0;
        for (uint32_t i = 0; i + 4 <= n1; i++) if (b[i] != t[i]) { uint32_t at = i & ~3u; double x = PlaceF(b + at), y = PlaceF(t + at), d = fabs(x - y); if (!(d <= 1e-5 * (1 + fabs(y)))) { if (!bad++) printf("  %s at %x: %g not %g (was %g)\n", nm, at, x, y, PlaceF(whole + at)); } else if (d > worst) worst = d; i = at + 3; }
        Say(!bad, nm); free(b); free(t); free(whole);
    }
    printf("%d ok, %d failed, at most %g off\n", oks, fails, worst);
    return fails != 0;
}
