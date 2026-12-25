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
    char l[300], o[260], m[2];
    memset(l, 'a', 299);
    l[299] = 0;
    if (VariantStrip(l, o, 260, m) || VariantPicture(l, "bc", o, 260)) { puts("FAIL long"); fails++; } else { oks++; }
    printf("%d ok, %d failed\n", oks, fails);
    return fails != 0;
}
