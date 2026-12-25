// gcc -std=gnu11 test_variant.c -o t && ./t
#include <stdio.h>
#include "VariantModel.h"
static int fails, oks;
static void Is(const char *a, const char *b, const char *what) {
    if (strcmp(a, b)) { printf("FAIL %s: '%s' not '%s'\n", what, a, b); fails++; } else { oks++; }
}
static void S(const char *in, const char *want, const char *plain) {
    char o[260] = "-", m[3] = "";
    VariantStrip(in, o, sizeof o, m);
    Is(m, want, in);
    Is(o, *want ? plain : "-", in);
}
static void P(const char *in, const char *m, const char *want) {
    char o[260];
    Is(VariantPicture(in, m, o, sizeof o) ? o : "-", want, in);
}
int main(void) {
    S("Item\\ObjectComponents\\Head\\helm_a_d_01~bc_DrM.m2", "bc", "Item\\ObjectComponents\\Head\\helm_a_d_01_DrM.m2");
    S("Item\\ObjectComponents\\Shoulder\\plate_x_l~07.m2", "07", "Item\\ObjectComponents\\Shoulder\\plate_x_l.m2");
    S("Item\\ObjectComponents\\Shoulder\\plate_x_l~7b", "7b", "Item\\ObjectComponents\\Shoulder\\plate_x_l");
    S("Item\\ObjectComponents\\Shoulder\\plate_x_l.m2", "", "");
    S("C\\GNOMER~1\\x.m2", "", "");
    S("C\\DIR~ab\\x.m2", "", "");
    S("C\\a~bcd.m2", "", "");
    S("C\\a~b.m2", "", "");
    S("C\\a~", "", "");
    S("~bc.m2", "", "");
    S("", "", "");
    P("Item\\Head\\h_T6888327.blp", "bc", "Item\\Head\\h_T6888~bc.blp");
    P("a\\wxyz.blp", "q1", "a\\w~q1.blp");
    P("a\\xyz.blp", "q1", "a\\~q1.blp");
    P("a\\xy.blp", "q1", "-");
    P("xyz.blp", "q1", "-");
    P("wxyz.blp", "q1", "w~q1.blp");
    P("a.b\\noend", "q1", "-");
    P("", "q1", "-");
    { // parts: 0, 2601, 2602, 2701, 2702, 5202, 102; batches point at them in a mixed order
        unsigned short ids[7] = { 0, 2601, 2602, 2701, 2702, 5202, 102 };
        unsigned char subs[7 * 32] = { 0 }, b[9 * 24], keep[9 * 24];
        int order[9] = { 2, 0, 1, 2, 4, 3, 5, 6, 0 };
        for (int i = 0; i < 7; i++) memcpy(subs + i * 32, ids + i, 2);
        for (int i = 0; i < 9; i++) { memset(b + i * 24, i + 1, 24); unsigned short s = (unsigned short)order[i]; memcpy(b + i * 24 + 4, &s, 2); }
        struct { const char *m; int n; int left[9]; } t[] = { { "0a", 5, { 1, 2, 5, 7, 8 } }, { "99", 5, { 1, 2, 5, 7, 8 } }, { "am", 7, { 0, 1, 3, 4, 6, 7, 8 } } };
        for (int k = 0; k < 3; k++) {
            memcpy(keep, b, sizeof b);
            unsigned n = VariantBatches(t[k].m, keep, 9, subs, 7);
            int good = n == (unsigned)t[k].n;
            for (unsigned i = 0; good && i < n; i++) good = memcmp(keep + i * 24, b + t[k].left[i] * 24, 24) == 0;
            if (good) oks++; else { printf("FAIL parts %s: %u\n", t[k].m, n); fails++; }
        }
        memcpy(keep, b, sizeof b);
        unsigned one = VariantBatches("0a", keep, 1, subs, 7); // only an xx02 part: nothing would be left, so all stays
        if (one == 1 && VariantBatches("0a", keep, 0, subs, 7) == 0 && memcmp(keep, b, sizeof b) == 0) oks++; else { puts("FAIL parts all"); fails++; }
    }
    char l[300], o[260], m[2];
    memset(l, 'a', 299);
    l[299] = 0;
    if (VariantStrip(l, o, 260, m) || VariantPicture(l, "bc", o, 260)) { puts("FAIL long"); fails++; } else { oks++; }
    printf("%d ok, %d failed\n", oks, fails);
    return fails != 0;
}
